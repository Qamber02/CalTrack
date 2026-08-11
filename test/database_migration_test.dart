import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:caltracker/data/db/database_helper.dart';

/// Runs the real SQLite engine on the host. Each test gets its own file under
/// the system temp directory rather than a shared in-memory URI, because the
/// downgrade and fixture cases need a database that survives being closed and
/// reopened.
late Directory _tempDir;

String _tempDbPath(String name) => '${_tempDir.path}/$name.db';

/// Reads `PRAGMA user_version` — the value sqflite stamps when the schema
/// version changes, and the thing a silent migration failure would corrupt.
Future<int> _readUserVersion(Database db) async {
  final List<Map<String, Object?>> rows =
      await db.rawQuery('PRAGMA user_version');
  return rows.first.values.first as int;
}

/// Opens a database through the app's own callbacks, exactly as
/// [DatabaseHelper] wires them, at a caller-chosen version.
Future<Database> _openWithAppCallbacks(String path, {required int version}) {
  return databaseFactory.openDatabase(
    path,
    options: OpenDatabaseOptions(
      version: version,
      onConfigure: DatabaseHelper.onConfigure,
      onCreate: DatabaseHelper.onCreate,
      onUpgrade: DatabaseHelper.onUpgrade,
      onDowngrade: DatabaseHelper.onDowngrade,
    ),
  );
}

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  setUp(() async {
    _tempDir = await Directory.systemTemp.createTemp('caltracker_migration_');
    DatabaseHelper.resetForTest();
  });

  tearDown(() async {
    DatabaseHelper.resetForTest();
    if (await _tempDir.exists()) {
      await _tempDir.delete(recursive: true);
    }
  });

  group('DatabaseHelper.instance', () {
    test('opens at the current schema version', () async {
      DatabaseHelper.overridePath = _tempDbPath('instance');
      final Database db = await DatabaseHelper.instance;

      expect(await _readUserVersion(db), DatabaseHelper.latestVersion);
      await db.close();
    });

    test('concurrent callers share one open', () async {
      DatabaseHelper.overridePath = _tempDbPath('concurrent');

      // Dashboard, Diary and Insights all resolve at startup. The old
      // null-check-then-await let each start its own open — and once
      // migrations exist, its own migration run.
      final List<Database> handles = await Future.wait(<Future<Database>>[
        DatabaseHelper.instance,
        DatabaseHelper.instance,
        DatabaseHelper.instance,
      ]);

      expect(identical(handles[0], handles[1]), isTrue);
      expect(identical(handles[1], handles[2]), isTrue);
      await handles.first.close();
    });

    test('foreign key enforcement is on', () async {
      DatabaseHelper.overridePath = _tempDbPath('fk_pragma');
      final Database db = await DatabaseHelper.instance;

      final List<Map<String, Object?>> rows =
          await db.rawQuery('PRAGMA foreign_keys');
      expect(
        rows.first.values.first,
        1,
        reason: 'ON DELETE CASCADE is inert with foreign_keys off',
      );
      await db.close();
    });

    test('deleting a meal cascades to its entries', () async {
      DatabaseHelper.overridePath = _tempDbPath('fk_cascade');
      final Database db = await DatabaseHelper.instance;

      final int mealId = await db.insert('meal', <String, Object?>{
        'date': '2026-08-11',
        'slot': 'lunch',
      });
      await db.insert('food_entry', <String, Object?>{
        'mealId': mealId,
        'name': 'Chicken rice',
        'grams': 300.0,
        'calories': 550.0,
        'proteinG': 40.0,
        'carbsG': 60.0,
        'fatG': 15.0,
        'fiberG': 2.0,
        'createdAt': '2026-08-11T12:30:00',
      });

      await db.delete('meal', where: 'id = ?', whereArgs: <Object?>[mealId]);

      expect(
        await db.query('food_entry'),
        isEmpty,
        reason: 'orphaned entries would corrupt every daily total',
      );
      await db.close();
    });
  });

  group('migration mechanics', () {
    test('a fresh install and a v1 upgrade converge on the same schema',
        () async {
      final Database fresh = await _openWithAppCallbacks(
        _tempDbPath('fresh'),
        version: DatabaseHelper.latestVersion,
      );
      final String freshSignature = await DatabaseHelper.schemaSignature(fresh);
      await fresh.close();

      // A v1 database, then upgraded through every registered step:
      final String upgradedPath = _tempDbPath('upgraded');
      final Database v1 = await _openWithAppCallbacks(upgradedPath, version: 1);
      await v1.close();

      final Database upgraded = await _openWithAppCallbacks(
        upgradedPath,
        version: DatabaseHelper.latestVersion,
      );
      final String upgradedSignature =
          await DatabaseHelper.schemaSignature(upgraded);
      expect(await _readUserVersion(upgraded), DatabaseHelper.latestVersion);
      await upgraded.close();

      expect(
        upgradedSignature,
        freshSignature,
        reason: 'schema drift between fresh and upgraded installs is the '
            'failure mode that only ever appears on someone else\'s phone',
      );
    });

    test('bumping the version without a step fails instead of stamping',
        () async {
      final String path = _tempDbPath('unregistered');
      final Database db = await _openWithAppCallbacks(
        path,
        version: DatabaseHelper.latestVersion,
      );
      await db.close();

      // Pretend latestVersion was bumped but _migrations was not updated.
      await expectLater(
        _openWithAppCallbacks(
          path,
          version: DatabaseHelper.latestVersion + 1,
        ),
        throwsA(isA<StateError>()),
      );

      // The version must not have moved — a stamped-but-unmigrated database is
      // unrepairable, because every later migration trusts the version.
      final Database reopened = await _openWithAppCallbacks(
        path,
        version: DatabaseHelper.latestVersion,
      );
      expect(await _readUserVersion(reopened), DatabaseHelper.latestVersion);
      await reopened.close();
    });

    test('a failed step rolls back and leaves the version untouched', () async {
      final String path = _tempDbPath('rollback');
      final Database db = await _openWithAppCallbacks(
        path,
        version: DatabaseHelper.latestVersion,
      );
      await db.close();

      // A step that half-applies, then throws. sqflite wraps onUpgrade in an
      // exclusive transaction, so the column must vanish with the rollback.
      final Future<Database> doomed = databaseFactory.openDatabase(
        path,
        options: OpenDatabaseOptions(
          version: DatabaseHelper.latestVersion + 1,
          onConfigure: DatabaseHelper.onConfigure,
          onUpgrade: (Database db, int oldVersion, int newVersion) async {
            await db
                .execute('ALTER TABLE profile ADD COLUMN migrationProbe TEXT');
            throw StateError('migration blew up halfway');
          },
        ),
      );
      await expectLater(doomed, throwsA(isA<StateError>()));

      final Database reopened = await _openWithAppCallbacks(
        path,
        version: DatabaseHelper.latestVersion,
      );
      final List<Map<String, Object?>> columns =
          await reopened.rawQuery('PRAGMA table_info(profile)');
      expect(
        columns.any((Map<String, Object?> c) => c['name'] == 'migrationProbe'),
        isFalse,
        reason:
            'a partial migration must roll back whole so the retry is clean',
      );
      expect(await _readUserVersion(reopened), DatabaseHelper.latestVersion);
      await reopened.close();
    });

    test('addColumnIfMissing is idempotent', () async {
      DatabaseHelper.overridePath = _tempDbPath('add_column');
      final Database db = await DatabaseHelper.instance;

      Future<int> probeColumnCount() async {
        final List<Map<String, Object?>> columns =
            await db.rawQuery('PRAGMA table_info(profile)');
        return columns
            .where((Map<String, Object?> c) => c['name'] == 'migrationProbe')
            .length;
      }

      await DatabaseHelper.addColumnIfMissing(
        db,
        'profile',
        'migrationProbe',
        "TEXT DEFAULT 'UTC'",
      );
      expect(await probeColumnCount(), 1);

      // Re-running must not throw `duplicate column name`, which would fail the
      // whole upgrade and block recovery of a mis-stamped database.
      await DatabaseHelper.addColumnIfMissing(
        db,
        'profile',
        'migrationProbe',
        "TEXT DEFAULT 'UTC'",
      );
      expect(await probeColumnCount(), 1);

      await db.close();
    });
  });

  group('downgrade', () {
    test('refuses to open and preserves the newer database', () async {
      final String path = _tempDbPath('downgrade');

      // A database written by a newer build, with a column this build knows
      // nothing about.
      final Database newer = await databaseFactory.openDatabase(
        path,
        options: OpenDatabaseOptions(
          version: DatabaseHelper.latestVersion + 1,
          onConfigure: DatabaseHelper.onConfigure,
          onCreate: (Database db, int version) async {
            await DatabaseHelper.onCreate(db, DatabaseHelper.latestVersion);
            await db.execute(
              "ALTER TABLE profile ADD COLUMN migrationProbe TEXT DEFAULT 'UTC'",
            );
          },
        ),
      );
      await newer.insert('profile', <String, Object?>{
        'id': 1,
        'age': 30,
        'sex': 'male',
        'heightCm': 180.0,
        'weightKg': 80.0,
        'targetWeightKg': 75.0,
        'activityLevel': 'moderate',
        'goal': 'cut',
        'createdAt': '2026-08-11T08:00:00',
      });
      await newer.close();

      // Sideloading the older APK must not open it.
      await expectLater(
        _openWithAppCallbacks(path, version: DatabaseHelper.latestVersion),
        throwsA(isA<StateError>()),
      );

      // The user's data is still there, and the version still reads newer —
      // the stock onDatabaseDowngradeDelete would have deleted both.
      final Database inspect = await databaseFactory.openDatabase(
        path,
        options: OpenDatabaseOptions(readOnly: true),
      );
      expect(await _readUserVersion(inspect), DatabaseHelper.latestVersion + 1);
      final List<Map<String, Object?>> profile = await inspect.query('profile');
      expect(profile, hasLength(1));
      expect(profile.first['weightKg'], 80.0);
      await inspect.close();
    });
  });

  group('shipped v1 fixture', () {
    test('upgrades to the current version without losing a row', () async {
      // Build the v1 database with the sqlite3 CLI, so the migration runs
      // against a file sqflite never created.
      final String fixturePath = _tempDbPath('v1_fixture');
      final ProcessResult seeded = await _runSqlite(
        fixturePath,
        '$_v1FixtureSql\n$_v1SeedSql',
      );
      expect(
        seeded.exitCode,
        0,
        reason: 'sqlite3 fixture setup failed: ${seeded.stderr}',
      );

      // Sanity-check the fixture really is a v1 database before migrating it.
      final ProcessResult versionCheck =
          await _runSqlite(fixturePath, 'PRAGMA user_version;');
      expect((versionCheck.stdout as String).trim(), '1');

      final Database upgraded = await _openWithAppCallbacks(
        fixturePath,
        version: DatabaseHelper.latestVersion,
      );
      expect(await _readUserVersion(upgraded), DatabaseHelper.latestVersion);

      // Every seeded row survived.
      final Map<String, int> expectedCounts = <String, int>{
        'profile': 1,
        'daily_goal': 1,
        'meal': 1,
        'food_entry': 1,
        'food': 1,
        'weight_log': 1,
        'water_log': 1,
        'ai_scan': 1,
        'ai_scan_result': 1,
        'ai_chat_message': 1,
      };
      for (final MapEntry<String, int> entry in expectedCounts.entries) {
        expect(
          await upgraded.query(entry.key),
          hasLength(entry.value),
          reason: '${entry.key} lost rows during migration',
        );
      }

      // And the values are intact, not just the row counts.
      final List<Map<String, Object?>> entries =
          await upgraded.query('food_entry');
      expect(entries.first['name'], 'Chicken rice');
      expect(entries.first['calories'], 550.0);

      final List<Map<String, Object?>> goals =
          await upgraded.query('daily_goal');
      expect(goals.first['waterMl'], 2500);

      final String migratedSignature =
          await DatabaseHelper.schemaSignature(upgraded);
      await upgraded.close();

      final Database fresh = await _openWithAppCallbacks(
        _tempDbPath('fixture_fresh'),
        version: DatabaseHelper.latestVersion,
      );
      final String freshSignature = await DatabaseHelper.schemaSignature(fresh);
      await fresh.close();

      expect(
        migratedSignature,
        freshSignature,
        reason: 'a real v1 database must land on the same schema as a fresh '
            'install',
      );
    });
  });
}

/// Pipes SQL into the sqlite3 CLI. Uses a script file rather than stdin so the
/// multi-statement DDL survives shell quoting untouched.
Future<ProcessResult> _runSqlite(String dbPath, String sql) async {
  final File script = File('${_tempDir.path}/script.sql');
  await script.writeAsString(sql, flush: true);
  return Process.run('sqlite3', <String>[dbPath, '.read ${script.path}']);
}

/// The exact DDL a shipped v1 install produced, ending with the user_version
/// stamp sqflite wrote on first open.
const String _v1FixtureSql = '''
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
);
CREATE TABLE daily_goal (
  date TEXT PRIMARY KEY,
  calories REAL NOT NULL,
  proteinG REAL NOT NULL,
  carbsG REAL NOT NULL,
  fatG REAL NOT NULL,
  waterMl INTEGER NOT NULL,
  isCustom INTEGER NOT NULL DEFAULT 0
);
CREATE TABLE meal (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  date TEXT NOT NULL,
  slot TEXT NOT NULL
);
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
);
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
);
CREATE TABLE weight_log (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  date TEXT NOT NULL,
  weightKg REAL NOT NULL
);
CREATE TABLE water_log (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  date TEXT NOT NULL,
  amountMl INTEGER NOT NULL
);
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
);
CREATE TABLE ai_scan_result (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  scanId INTEGER NOT NULL,
  resultJson TEXT NOT NULL,
  FOREIGN KEY (scanId) REFERENCES ai_scan (id) ON DELETE CASCADE
);
CREATE TABLE ai_chat_message (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  createdAt TEXT NOT NULL,
  role TEXT NOT NULL,
  content TEXT NOT NULL
);
CREATE INDEX idx_meal_date ON meal(date);
CREATE INDEX idx_food_entry_created ON food_entry(createdAt);
CREATE INDEX idx_weight_log_date ON weight_log(date);
CREATE INDEX idx_water_log_date ON water_log(date);
CREATE INDEX idx_ai_scan_created ON ai_scan(createdAt);
PRAGMA user_version = 1;
''';

/// One row in every table, as a device with real usage would have.
const String _v1SeedSql = '''
INSERT INTO profile (id, age, sex, heightCm, weightKg, targetWeightKg,
  activityLevel, goal, createdAt)
  VALUES (1, 30, 'male', 180.0, 80.0, 75.0, 'moderate', 'cut',
  '2026-08-11T08:00:00');
INSERT INTO daily_goal (date, calories, proteinG, carbsG, fatG, waterMl,
  isCustom) VALUES ('2026-08-11', 2200.0, 150.0, 220.0, 70.0, 2500, 0);
INSERT INTO meal (id, date, slot) VALUES (1, '2026-08-11', 'lunch');
INSERT INTO ai_scan (id, createdAt, imageSha256, status, modelId, latencyMs,
  promptTokens, retainImage, thumbnailPath)
  VALUES (1, '2026-08-11T12:29:00', 'abc123', 'success', 'groq-llama', 1200,
  100, 0, '/thumb.jpg');
INSERT INTO ai_scan_result (id, scanId, resultJson)
  VALUES (1, 1, '{"ok":true}');
INSERT INTO food (id, name, calories, proteinG, carbsG, fatG, fiberG, isCustom,
  lastUsedAt) VALUES (1, 'Chicken rice', 550.0, 40.0, 60.0, 15.0, 2.0, 1,
  '2026-08-11T12:30:00');
INSERT INTO food_entry (id, mealId, foodId, name, grams, serving, calories,
  proteinG, carbsG, fatG, fiberG, aiEstimateJson, scanId, createdAt)
  VALUES (1, 1, 1, 'Chicken rice', 300.0, NULL, 550.0, 40.0, 60.0, 15.0, 2.0,
  NULL, 1, '2026-08-11T12:30:00');
INSERT INTO weight_log (id, date, weightKg) VALUES (1, '2026-08-11', 80.0);
INSERT INTO water_log (id, date, amountMl) VALUES (1, '2026-08-11', 500);
INSERT INTO ai_chat_message (id, createdAt, role, content)
  VALUES (1, '2026-08-11T12:00:00', 'user', 'hello');
''';
