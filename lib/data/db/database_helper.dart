import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:path/path.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

/// One forward-only schema step.
///
/// The [Database] handed to a step is already inside the exclusive transaction
/// sqflite opens around the whole upgrade, so a step must not start its own
/// transaction, and must not reach for a DAO — every DAO resolves
/// [DatabaseHelper.instance], which would re-enter the open that is still in
/// progress. Use the passed handle and raw SQL only.
typedef _MigrationStep = Future<void> Function(Database db);

class DatabaseHelper {
  static const String _dbName = 'caltracker.db';

  /// Schema version the code expects. Bump by exactly one per schema change and
  /// register the matching step in [_migrations] — see that field's doc.
  static const int latestVersion = 4;

  static Future<Database>? _open;
  static String? _overridePath;

  /// Caches the [Future] rather than the resolved [Database]: Dashboard, Diary
  /// and Insights providers all resolve at startup, and a `_database != null`
  /// check before an `await` lets every one of them start its own open. Two
  /// concurrent opens means two concurrent migration runs.
  static Future<Database> get instance async {
    final Future<Database> pending = _open ??= _initDatabase();
    try {
      return await pending;
    } catch (_) {
      // Don't cache a permanently failed open — let the next caller retry.
      if (identical(_open, pending)) _open = null;
      rethrow;
    }
  }

  static Future<Database> _initDatabase() async {
    // Tests replace the path with an in-memory URI; the real app uses the
    // documents directory.
    final String path = _overridePath ??
        join((await getApplicationDocumentsDirectory()).path, _dbName);

    return await openDatabase(
      path,
      version: latestVersion,
      onConfigure: onConfigure,
      onCreate: onCreate,
      onUpgrade: onUpgrade,
      onDowngrade: onDowngrade,
    );
  }

  // -- Test seams -----------------------------------------------------------

  /// Points [instance] at a caller-supplied path instead of the device
  /// database. The tests use a shared-cache in-memory URI.
  @visibleForTesting
  static String? get overridePath => _overridePath;

  @visibleForTesting
  static set overridePath(String? path) => _overridePath = path;

  /// Clears the cached open and the path override between tests.
  @visibleForTesting
  static void resetForTest() {
    _open = null;
    _overridePath = null;
  }

  /// Runs before [onCreate]/[onUpgrade] and, unlike them, outside sqflite's
  /// transaction — the only place `foreign_keys` can be set, since SQLite makes
  /// that pragma a silent no-op inside one. Without this the `ON DELETE
  /// CASCADE` / `SET NULL` clauses in the schema below are decorative, because
  /// SQLite defaults the enforcement off on every new connection.
  ///
  /// A future step that needs the 12-step table rebuild cannot turn this back
  /// off from inside the upgrade transaction; use `PRAGMA defer_foreign_keys`,
  /// which is transaction-scoped, instead.
  @visibleForTesting
  static Future<void> onConfigure(Database db) async {
    await db.execute('PRAGMA foreign_keys = ON');
  }

  /// Fresh install: lay down the frozen v1 baseline, then replay every
  /// migration on top of it.
  ///
  /// Replaying costs microseconds and buys the guarantee that a fresh install
  /// and an upgraded install converge on the same schema. The alternative —
  /// keeping [_createSchemaV1] current with the latest shape — is how schemas
  /// drift: it works on the developer's fresh install and breaks only on a
  /// device that upgraded.
  @visibleForTesting
  static Future<void> onCreate(Database db, int version) async {
    await _createSchemaV1(db);
    await _applyMigrations(db, from: 1, to: version);
  }

  @visibleForTesting
  static Future<void> onUpgrade(
    Database db,
    int oldVersion,
    int newVersion,
  ) async {
    await _applyMigrations(db, from: oldVersion, to: newVersion);
  }

  /// Refuses to open a database written by a newer build.
  ///
  /// sqflite stamps the new version whether or not this callback changes
  /// anything, so leaving it unset would relabel a newer schema as older and
  /// make the next upgrade re-run an already-applied step (`duplicate column
  /// name`). The stock [onDatabaseDowngradeDelete] avoids that by deleting the
  /// database, which costs the user every entry they have logged. Failing the
  /// open keeps the data intact and is recoverable by reinstalling the newer
  /// build — which matters because release APKs are sideloaded, so installing
  /// an older one is a single tap.
  @visibleForTesting
  static Future<void> onDowngrade(
    Database db,
    int oldVersion,
    int newVersion,
  ) async {
    throw StateError(
      'caltracker.db is at schema version $oldVersion but this build expects '
      '$newVersion. Downgrading would corrupt or delete existing entries. '
      'Reinstall the newer build to keep your data.',
    );
  }

  /// Applies each registered step in order, exclusive of [from], inclusive of
  /// [to].
  static Future<void> _applyMigrations(
    Database db, {
    required int from,
    required int to,
  }) async {
    for (int version = from + 1; version <= to; version++) {
      final _MigrationStep? step = _migrations[version];
      if (step == null) {
        // Bumping latestVersion without registering the step would let sqflite
        // stamp the new version onto an unchanged schema. The version would
        // then claim work that never happened, so no later migration could
        // repair it, and the mismatch would surface only on devices that
        // upgraded. Fail the open loudly instead.
        throw StateError(
          'No migration registered for schema version $version. Add it to '
          'DatabaseHelper._migrations before bumping latestVersion.',
        );
      }
      await step(db);
    }
  }

  /// Forward-only, append-only. The key is the version a step *produces*: entry
  /// `N` runs against a version `N - 1` database.
  ///
  /// To add one:
  ///   1. Bump [latestVersion] by exactly one.
  ///   2. Register the step here under that number.
  ///
  /// Never edit a step that has shipped, and never edit [_createSchemaV1] —
  /// installs in the wild have already run both, so changing them changes
  /// nothing on those devices while silently moving fresh installs.
  ///
  /// Keep steps additive. SQLite can only add columns that are nullable or
  /// carry a constant `DEFAULT`, and a bare `NOT NULL` will be rejected;
  /// dropping or renaming needs the 12-step table rebuild, which is worth
  /// avoiding until something genuinely requires it.
  ///
  /// ```dart
  /// 2: (Database db) async {
  ///   await addColumnIfMissing(db, 'profile', 'timezone', 'TEXT');
  ///   await db.execute(
  ///     'CREATE INDEX IF NOT EXISTS idx_food_entry_meal ON food_entry(mealId)',
  ///   );
  ///   // Backfills belong in the same step as the column they fill.
  ///   await db.update(
  ///     'profile',
  ///     <String, Object?>{'timezone': 'UTC'},
  ///     where: 'timezone IS NULL',
  ///   );
  /// },
  /// ```
  static final Map<int, _MigrationStep> _migrations = <int, _MigrationStep>{
    // Makes AI usage measurable. `promptTokens` shipped in v1 and was never
    // populated, but counting input tokens alone cannot describe a scan's cost:
    // output tokens bill at a different rate. `providerId` was live-only too —
    // ScanResult carried it to the UI while the row recorded just the model, so
    // no historical scan could be attributed to the provider whose quota it
    // spent. That is the question BYO keys actually raise.
    //
    // Both are nullable with no default: rows written before this step have no
    // usage figures, and a zero would understate real totals rather than admit
    // the gap.
    2: (Database db) async {
      await addColumnIfMissing(db, 'ai_scan', 'completionTokens', 'INTEGER');
      await addColumnIfMissing(db, 'ai_scan', 'providerId', 'TEXT');
    },

    // Duplicate-image lookup. `imageSha256` shipped in v1 and has been written
    // on every scan since, but nothing ever queried it, so the only index on
    // this table covers createdAt. Checking a hash before calling a provider
    // would otherwise scan every scan ever taken, on the latency path of the
    // feature meant to avoid a network round trip.
    //
    // Not UNIQUE: the same photo may legitimately be scanned more than once
    // (a re-scan after the offer is declined), and the lookup wants the most
    // recent match rather than a constraint violation.
    //
    // The second index is on the child side of the ai_scan_result foreign key.
    // SQLite does not index foreign keys automatically, and without it the
    // lookup's join drives from ai_scan_result — a full scan of one JSON blob
    // per scan ever recorded — which made the hash index above useless for the
    // query it was added for (EXPLAIN QUERY PLAN confirms both plans). It also
    // means the existing ON DELETE CASCADE re-scanned that table on every
    // delete.
    3: (Database db) async {
      await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_ai_scan_sha '
        'ON ai_scan(imageSha256)',
      );
      await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_ai_scan_result_scan '
        'ON ai_scan_result(scanId)',
      );
    },

    // Fast meal slot lookups. Index on meal(date, slot) optimizes getOrCreateMeal
    // and dailyEntriesBySlotProvider queries.
    4: (Database db) async {
      await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_meal_date_slot ON meal(date, slot)',
      );
    },
  };

  /// Adds a column only if it is absent, for use by steps in [_migrations].
  ///
  /// SQLite has no `ADD COLUMN IF NOT EXISTS`, and a re-applied step would fail
  /// the entire upgrade with `duplicate column name`. That matters for
  /// recovering a database that was stamped with a version whose columns it
  /// never received.
  static Future<void> addColumnIfMissing(
    Database db,
    String table,
    String column,
    String definition,
  ) async {
    final List<Map<String, Object?>> columns = await db.rawQuery(
      'PRAGMA table_info($table)',
    );
    final bool exists = columns.any(
      (Map<String, Object?> row) => row['name'] == column,
    );
    if (exists) return;
    await db.execute('ALTER TABLE $table ADD COLUMN $column $definition');
  }

  /// Whitespace-normalised dump of every table and index, so a test can assert
  /// that a database migrated from v1 matches one created fresh.
  @visibleForTesting
  static Future<String> schemaSignature(Database db) async {
    final List<Map<String, Object?>> rows = await db.rawQuery(
      "SELECT type, name, sql FROM sqlite_master "
      "WHERE name NOT LIKE 'sqlite_%' ORDER BY type, name",
    );
    return rows.map((Map<String, Object?> row) {
      final String sql =
          (row['sql'] as String? ?? '').replaceAll(RegExp(r'\s+'), ' ').trim();
      return '${row['type']} ${row['name']}: $sql';
    }).join('\n');
  }

  /// The v1 baseline, frozen as shipped. Every change since lives in
  /// [_migrations] instead.
  static Future<void> _createSchemaV1(Database db) async {
    await db.execute('''
      CREATE TABLE profile (
        id INTEGER PRIMARY KEY,
        age INTEGER NOT NULL,
        sex TEXT NOT NULL,
        heightCm REAL NOT NULL,
        weightKg REAL NOT NULL,
        targetWeightKg REAL NOT NULL,
        activityLevel TEXT NOT NULL,
        goal TEXT NOT NULL,
        createdAt TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE daily_goal (
        date TEXT PRIMARY KEY,
        calories REAL NOT NULL,
        proteinG REAL NOT NULL,
        carbsG REAL NOT NULL,
        fatG REAL NOT NULL,
        waterMl INTEGER NOT NULL,
        isCustom INTEGER NOT NULL DEFAULT 0
      )
    ''');

    await db.execute('''
      CREATE TABLE meal (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        date TEXT NOT NULL,
        slot TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE food_entry (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        mealId INTEGER NOT NULL,
        foodId INTEGER,
        name TEXT NOT NULL,
        grams REAL NOT NULL,
        serving TEXT,
        calories REAL NOT NULL,
        proteinG REAL NOT NULL,
        carbsG REAL NOT NULL,
        fatG REAL NOT NULL,
        fiberG REAL NOT NULL DEFAULT 0,
        aiEstimateJson TEXT,
        scanId INTEGER,
        createdAt TEXT NOT NULL,
        FOREIGN KEY (mealId) REFERENCES meal (id) ON DELETE CASCADE,
        FOREIGN KEY (foodId) REFERENCES food (id) ON DELETE SET NULL,
        FOREIGN KEY (scanId) REFERENCES ai_scan (id) ON DELETE SET NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE food (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        calories REAL NOT NULL,
        proteinG REAL NOT NULL,
        carbsG REAL NOT NULL,
        fatG REAL NOT NULL,
        fiberG REAL NOT NULL DEFAULT 0,
        isCustom INTEGER NOT NULL DEFAULT 1,
        lastUsedAt TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE weight_log (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        date TEXT NOT NULL,
        weightKg REAL NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE water_log (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        date TEXT NOT NULL,
        amountMl INTEGER NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE ai_scan (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        createdAt TEXT NOT NULL,
        imageSha256 TEXT NOT NULL,
        status TEXT NOT NULL,
        modelId TEXT,
        latencyMs INTEGER,
        promptTokens INTEGER,
        retainImage INTEGER NOT NULL DEFAULT 0,
        thumbnailPath TEXT
      )
    ''');

    await db.execute('''
      CREATE TABLE ai_scan_result (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        scanId INTEGER NOT NULL,
        resultJson TEXT NOT NULL,
        FOREIGN KEY (scanId) REFERENCES ai_scan (id) ON DELETE CASCADE
      )
    ''');

    await db.execute('''
      CREATE TABLE ai_chat_message (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        createdAt TEXT NOT NULL,
        role TEXT NOT NULL,
        content TEXT NOT NULL
      )
    ''');

    // Index date columns for fast aggregate queries
    await db.execute('CREATE INDEX idx_meal_date ON meal(date);');
    await db.execute(
      'CREATE INDEX idx_food_entry_created ON food_entry(createdAt);',
    );
    await db.execute('CREATE INDEX idx_weight_log_date ON weight_log(date);');
    await db.execute('CREATE INDEX idx_water_log_date ON water_log(date);');
    await db.execute('CREATE INDEX idx_ai_scan_created ON ai_scan(createdAt);');
  }
}
