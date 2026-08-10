import 'package:path/path.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

class DatabaseHelper {
  static const String _dbName = 'caltracker.db';
  static const int _dbVersion = 1;

  static Database? _database;

  static Future<Database> get instance async {
    if (_database != null) return _database!;
    _database = await _initDatabase();
    return _database!;
  }

  static Future<Database> _initDatabase() async {
    final docsDir = await getApplicationDocumentsDirectory();
    final path = join(docsDir.path, _dbName);

    return await openDatabase(
      path,
      version: _dbVersion,
      onCreate: _onCreate,
      onUpgrade: _onUpgrade,
    );
  }

  static Future<void> _onCreate(Database db, int version) async {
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
    await db.execute('CREATE INDEX idx_food_entry_created ON food_entry(createdAt);');
    await db.execute('CREATE INDEX idx_weight_log_date ON weight_log(date);');
    await db.execute('CREATE INDEX idx_water_log_date ON water_log(date);');
    await db.execute('CREATE INDEX idx_ai_scan_created ON ai_scan(createdAt);');
  }

  static Future<void> _onUpgrade(Database db, int oldVersion, int newVersion) async {
    // Migration paths will be added here as schema versions increment
  }
}
