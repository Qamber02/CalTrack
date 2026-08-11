import 'dart:io';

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
    _tempDir = Directory.systemTemp.createTempSync('food_library_test_');
  });

  tearDownAll(() {
    DatabaseHelper.resetForTest();
    if (_tempDir.existsSync()) _tempDir.deleteSync(recursive: true);
  });

  setUp(() async {
    DatabaseHelper.resetForTest();
  });

  group('FoodDao & Food Library', () {
    test('inserts, searches, lists, and deletes food items', () async {
      await _openDb('food_test_1');
      final FoodDao dao = FoodDao();

      final FoodItem chicken = FoodItem(
        name: 'Grilled Chicken Breast',
        per100g: const Nutrition(
          calories: 165,
          proteinG: 31,
          carbsG: 0,
          fatG: 3.6,
        ),
        isCustom: true,
        lastUsedAt: DateTime.now(),
      );

      final FoodItem rice = FoodItem(
        name: 'Basmati Rice cooked',
        per100g: const Nutrition(
          calories: 130,
          proteinG: 2.7,
          carbsG: 28,
          fatG: 0.3,
        ),
        isCustom: true,
        lastUsedAt: DateTime.now().subtract(const Duration(hours: 1)),
      );

      final int id1 = await dao.insertFoodItem(chicken);
      await dao.insertFoodItem(rice);

      final List<FoodItem> recents = await dao.getRecentFoods();
      expect(recents, hasLength(2));
      expect(recents.first.name, 'Grilled Chicken Breast');

      final List<FoodItem> searchResults = await dao.searchFoodItems('Rice');
      expect(searchResults, hasLength(1));
      expect(searchResults.first.name, 'Basmati Rice cooked');

      await dao.deleteFoodItem(id1);
      final List<FoodItem> remaining = await dao.getRecentFoods();
      expect(remaining, hasLength(1));
      expect(remaining.first.name, 'Basmati Rice cooked');
    });
  });
}
