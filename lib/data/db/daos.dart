import 'package:sqflite/sqflite.dart';

import '../models/ai_scan_entry.dart';
import '../models/chat_message.dart';
import '../models/daily_goal.dart';
import '../models/food_entry.dart';
import '../models/log_entries.dart';
import '../models/nutrition.dart';
import '../models/profile.dart';
import '../models/scan_result.dart';
import 'database_helper.dart';

class ProfileDao {
  Future<Profile?> getProfile() async {
    final Database db = await DatabaseHelper.instance;
    final List<Map<String, dynamic>> maps = await db.query(
      'profile',
      where: 'id = ?',
      whereArgs: [1],
    );
    if (maps.isEmpty) return null;
    return Profile.fromMap(maps.first);
  }

  Future<void> saveProfile(Profile profile) async {
    final Database db = await DatabaseHelper.instance;
    await db.insert(
      'profile',
      profile.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }
}

class DailyGoalDao {
  Future<DailyGoal?> getGoalForDate(String date) async {
    final Database db = await DatabaseHelper.instance;
    final List<Map<String, dynamic>> maps = await db.query(
      'daily_goal',
      where: 'date = ?',
      whereArgs: [date],
    );
    if (maps.isEmpty) return null;
    return DailyGoal.fromMap(maps.first);
  }

  Future<void> saveGoal(DailyGoal goal) async {
    final Database db = await DatabaseHelper.instance;
    await db.insert(
      'daily_goal',
      goal.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }
}

class MealDao {
  Future<Meal> getOrCreateMeal(String date, MealSlot slot) async {
    final Database db = await DatabaseHelper.instance;
    final List<Map<String, dynamic>> maps = await db.query(
      'meal',
      where: 'date = ? AND slot = ?',
      whereArgs: [date, slot.name],
    );
    if (maps.isNotEmpty) {
      return Meal.fromMap(maps.first);
    }
    final Meal newMeal = Meal(date: date, slot: slot);
    final int id = await db.insert('meal', newMeal.toMap());
    return Meal(id: id, date: date, slot: slot);
  }

  Future<List<Meal>> getMealsForDate(String date) async {
    final Database db = await DatabaseHelper.instance;
    final List<Map<String, dynamic>> maps = await db.query(
      'meal',
      where: 'date = ?',
      whereArgs: [date],
    );
    return maps.map(Meal.fromMap).toList();
  }
}

class FoodEntryDao {
  Future<int> insertEntry(FoodEntry entry) async {
    final Database db = await DatabaseHelper.instance;
    return await db.insert('food_entry', entry.toMap());
  }

  Future<void> updateEntry(FoodEntry entry) async {
    final Database db = await DatabaseHelper.instance;
    await db.update(
      'food_entry',
      entry.toMap(),
      where: 'id = ?',
      whereArgs: [entry.id],
    );
  }

  Future<void> deleteEntry(int id) async {
    final Database db = await DatabaseHelper.instance;
    await db.delete('food_entry', where: 'id = ?', whereArgs: [id]);
  }

  Future<List<FoodEntry>> getEntriesForMeal(int mealId) async {
    final Database db = await DatabaseHelper.instance;
    final List<Map<String, dynamic>> maps = await db.query(
      'food_entry',
      where: 'mealId = ?',
      whereArgs: [mealId],
      orderBy: 'createdAt ASC',
    );
    return maps.map(FoodEntry.fromMap).toList();
  }

  /// Projects `m.slot` so callers can group by meal without a second query.
  /// Without it every screen sees a flat list and cannot tell breakfast from
  /// dinner.
  Future<List<FoodEntry>> getEntriesForDate(String date) async {
    final Database db = await DatabaseHelper.instance;
    final List<Map<String, dynamic>> maps = await db.rawQuery('''
      SELECT fe.*, m.slot AS slot FROM food_entry fe
      INNER JOIN meal m ON fe.mealId = m.id
      WHERE m.date = ?
      ORDER BY fe.createdAt ASC
    ''', [date],);
    return maps.map(FoodEntry.fromMap).toList();
  }

  Future<List<FoodEntry>> getEntriesBetweenDates(String startDate, String endDate) async {
    final Database db = await DatabaseHelper.instance;
    final List<Map<String, dynamic>> maps = await db.rawQuery('''
      SELECT fe.*, m.slot AS slot, m.date AS mealDate FROM food_entry fe
      INNER JOIN meal m ON fe.mealId = m.id
      WHERE m.date >= ? AND m.date <= ?
      ORDER BY m.date ASC
    ''', [startDate, endDate],);
    return maps.map(FoodEntry.fromMap).toList();
  }

  /// Daily calorie totals across a date range, aggregated in SQL rather than by
  /// loading every row. Backs the Insights weekly trend.
  Future<Map<String, double>> getDailyCalorieTotals(
    String startDate,
    String endDate,
  ) async {
    final Database db = await DatabaseHelper.instance;
    final List<Map<String, dynamic>> maps = await db.rawQuery('''
      SELECT m.date AS date, SUM(fe.calories) AS totalCalories
      FROM food_entry fe
      INNER JOIN meal m ON fe.mealId = m.id
      WHERE m.date >= ? AND m.date <= ?
      GROUP BY m.date
      ORDER BY m.date ASC
    ''', [startDate, endDate],);

    return <String, double>{
      for (final Map<String, dynamic> row in maps)
        row['date'] as String: (row['totalCalories'] as num? ?? 0).toDouble(),
    };
  }
}

class LogsDao {
  // Weight logs
  Future<void> logWeight(String date, double weightKg) async {
    final Database db = await DatabaseHelper.instance;
    await db.insert(
      'weight_log',
      WeightLog(date: date, weightKg: weightKg).toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<List<WeightLog>> getWeightLogs({int limit = 30}) async {
    final Database db = await DatabaseHelper.instance;
    final List<Map<String, dynamic>> maps = await db.query(
      'weight_log',
      orderBy: 'date DESC',
      limit: limit,
    );
    return maps.map(WeightLog.fromMap).toList();
  }

  // Water logs
  Future<void> setWaterForDate(String date, int amountMl) async {
    final Database db = await DatabaseHelper.instance;
    final List<Map<String, dynamic>> maps = await db.query(
      'water_log',
      where: 'date = ?',
      whereArgs: [date],
    );
    if (maps.isNotEmpty) {
      await db.update(
        'water_log',
        {'amountMl': amountMl},
        where: 'date = ?',
        whereArgs: [date],
      );
    } else {
      await db.insert('water_log', WaterLog(date: date, amountMl: amountMl).toMap());
    }
  }

  Future<int> getWaterForDate(String date) async {
    final Database db = await DatabaseHelper.instance;
    final List<Map<String, dynamic>> maps = await db.query(
      'water_log',
      where: 'date = ?',
      whereArgs: [date],
    );
    if (maps.isEmpty) return 0;
    return maps.first['amountMl'] as int;
  }
}

class AiScanDao {
  Future<int> insertScan(AiScanEntry scan, ScanResult result) async {
    final Database db = await DatabaseHelper.instance;
    return await db.transaction((txn) async {
      final int scanId = await txn.insert('ai_scan', scan.toMap());
      await txn.insert('ai_scan_result', {
        'scanId': scanId,
        'resultJson': result.encode(),
      });
      return scanId;
    });
  }

  Future<List<AiScanEntry>> getScansToPurge(int keepDays) async {
    final Database db = await DatabaseHelper.instance;
    final DateTime cutoff = DateTime.now().subtract(Duration(days: keepDays));
    final List<Map<String, dynamic>> maps = await db.query(
      'ai_scan',
      where: 'retainImage = 0 AND thumbnailPath IS NOT NULL AND createdAt < ?',
      whereArgs: [cutoff.toIso8601String()],
    );
    return maps.map(AiScanEntry.fromMap).toList();
  }

  Future<void> updateScanThumbnail(int scanId, String? path) async {
    final Database db = await DatabaseHelper.instance;
    await db.update(
      'ai_scan',
      {'thumbnailPath': path},
      where: 'id = ?',
      whereArgs: [scanId],
    );
  }
}

class ChatDao {
  Future<List<ChatMessage>> getRecentMessages({int limit = 50}) async {
    final Database db = await DatabaseHelper.instance;
    final List<Map<String, dynamic>> maps = await db.query(
      'ai_chat_message',
      orderBy: 'createdAt ASC',
      limit: limit,
    );
    return maps.map(ChatMessage.fromMap).toList();
  }

  Future<int> insertMessage(ChatMessage msg) async {
    final Database db = await DatabaseHelper.instance;
    return await db.insert('ai_chat_message', msg.toMap());
  }

  Future<void> clearHistory() async {
    final Database db = await DatabaseHelper.instance;
    await db.delete('ai_chat_message');
  }
}
