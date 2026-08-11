import 'dart:io';

import 'package:caltracker/core/services/backup_service.dart';
import 'package:caltracker/data/db/daos.dart';
import 'package:caltracker/data/db/database_helper.dart';
import 'package:caltracker/data/models/log_entries.dart';
import 'package:caltracker/data/models/nutrition.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

late Directory _tempDir;

Future<Database> _openDb(String name) async {
  DatabaseHelper.overridePath = '${_tempDir.path}/$name.db';
  return DatabaseHelper.instance;
}

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    _tempDir = Directory.systemTemp.createTempSync('backup_test_');
  });

  tearDownAll(() {
    DatabaseHelper.resetForTest();
    if (_tempDir.existsSync()) _tempDir.deleteSync(recursive: true);
  });

  setUp(() async {
    DatabaseHelper.resetForTest();
  });

  group('BackupService', () {
    test('exports database data to JSON and restores it via importFromJson', () async {
      await _openDb('backup_test_1');
      final FoodDao foodDao = FoodDao();
      final LogsDao logsDao = LogsDao();

      await foodDao.insertFoodItem(
        FoodItem(
          name: 'Apple',
          per100g: const Nutrition(calories: 52, proteinG: 0.3, carbsG: 14, fatG: 0.2),
          isCustom: true,
          lastUsedAt: DateTime.now(),
        ),
      );
      await logsDao.logWeight('2026-08-11', 75.0);

      final String jsonStr = await BackupService.exportToJson();
      expect(jsonStr, contains('"version": 1'));
      expect(jsonStr, contains('Apple'));
      expect(jsonStr, contains('75.0'));

      // Open new DB and restore from JSON
      DatabaseHelper.resetForTest();
      await _openDb('backup_test_2');

      final int importedCount = await BackupService.importFromJson(jsonStr);
      expect(importedCount, greaterThanOrEqualTo(2));

      final List<FoodItem> foods = await foodDao.getRecentFoods();
      expect(foods, hasLength(1));
      expect(foods.first.name, 'Apple');

      final List<WeightLog> weightLogs = await logsDao.getWeightLogs();
      expect(weightLogs, hasLength(1));
      expect(weightLogs.first.weightKg, 75.0);
    });

    test('throws FormatException on malformed JSON import', () async {
      await _openDb('backup_test_3');
      expect(
        () => BackupService.importFromJson('{"invalid": true}'),
        throwsA(isA<FormatException>()),
      );
    });
  });
}
