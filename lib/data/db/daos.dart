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

  /// The most recent goal row strictly before [date], or null if [date] is the
  /// first day ever logged.
  ///
  /// Lets a newly created day inherit the previous day's water target instead of
  /// resetting to the model default. `date` is the `TEXT` primary key in
  /// `YYYY-MM-DD` form, so lexicographic ordering is chronological ordering and
  /// this is a single-row walk of the primary key index.
  Future<DailyGoal?> getMostRecentGoalBefore(String date) async {
    final Database db = await DatabaseHelper.instance;
    final List<Map<String, dynamic>> maps = await db.query(
      'daily_goal',
      where: 'date < ?',
      whereArgs: [date],
      orderBy: 'date DESC',
      limit: 1,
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

  /// Persists just the water target for [date], leaving that day's calorie and
  /// macro targets and its `isCustom` flag untouched.
  ///
  /// A column-scoped `UPDATE` rather than read-modify-write through [saveGoal],
  /// which is a whole-row `ConflictAlgorithm.replace`: this structurally cannot
  /// reset the other columns, and two concurrent callers cannot lose one
  /// another's write.
  ///
  /// `isCustom` is preserved rather than set. It records whether the *macro*
  /// targets were user-overridden — the flag a future "recompute targets when
  /// weight changes" pass would key off. Flipping it because someone nudged
  /// their water goal would make that pass skip the day and silently strand
  /// stale macro targets.
  ///
  /// [amountMl] is clamped here rather than at the call site so that no caller
  /// can bypass it; the value reaches the dashboard as a divisor.
  ///
  /// Returns false when [date] has no goal row yet, which is the pre-onboarding
  /// case — seeding one needs the profile-based macro calculation owned by
  /// `dailyGoalProvider`, not by a DAO.
  Future<bool> setWaterTarget(String date, int amountMl) async {
    final Database db = await DatabaseHelper.instance;
    final int rows = await db.update(
      'daily_goal',
      <String, Object?>{
        'waterMl': amountMl.clamp(kMinWaterTargetMl, kMaxWaterTargetMl),
      },
      where: 'date = ?',
      whereArgs: <Object?>[date],
    );
    return rows > 0;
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
    final List<Map<String, dynamic>> existing = await db.query(
      'weight_log',
      where: 'date = ?',
      whereArgs: <Object>[date],
    );
    if (existing.isNotEmpty) {
      await db.update(
        'weight_log',
        <String, Object?>{'weightKg': weightKg},
        where: 'date = ?',
        whereArgs: <Object>[date],
      );
    } else {
      await db.insert(
        'weight_log',
        WeightLog(date: date, weightKg: weightKg).toMap(),
      );
    }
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

  Future<void> deleteWeightLog(int id) async {
    final Database db = await DatabaseHelper.instance;
    await db.delete('weight_log', where: 'id = ?', whereArgs: [id]);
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

  /// The most recent reusable scan of the image with [imageSha256], or null.
  ///
  /// "Reusable" is narrower than "present". A row qualifies only when its status
  /// is `ok` and its stored result JSON is non-empty: an `unidentifiable` scan
  /// has nothing worth replaying, and offering to reuse one would just hand back
  /// the failure the user is retrying.
  ///
  /// [imageSha256] is the hash of the *original file bytes*, taken by
  /// [ImageProcessingService.compressAndStripExif] before compression. A match
  /// therefore means the identical file was submitted again — the same gallery
  /// item picked twice — not that two photographs look alike. Two camera
  /// captures of one plate differ in sensor noise and EXIF timestamp, so they
  /// will not collide, which is the conservative direction: a missed reuse costs
  /// one request, a false reuse would attach the wrong numbers to a meal.
  ///
  /// Populates [AiScanEntry.resultJson] via a join. Every other read of this
  /// table left that field null — `fromMap` accepts it as a named parameter that
  /// no caller passed — which made stored results write-only.
  ///
  /// The caller must re-validate the decoded result rather than trusting it; see
  /// [revalidateStoredResult].
  Future<AiScanEntry?> findReusableScanByHash(String imageSha256) async {
    if (imageSha256.isEmpty) return null;
    final Database db = await DatabaseHelper.instance;
    final List<Map<String, dynamic>> maps = await db.rawQuery('''
      SELECT s.*, r.resultJson AS resultJson
      FROM ai_scan s
      INNER JOIN ai_scan_result r ON r.scanId = s.id
      WHERE s.imageSha256 = ?
        AND s.status = ?
        AND r.resultJson IS NOT NULL
        AND r.resultJson != ''
      ORDER BY s.createdAt DESC, s.id DESC
      LIMIT 1
    ''', <Object?>[imageSha256, ScanStatus.ok.wire],);

    if (maps.isEmpty) return null;
    return AiScanEntry.fromMap(
      maps.first,
      resultJson: maps.first['resultJson'] as String?,
    );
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

  /// Scan counts and token totals per provider, for scans at or after [since].
  ///
  /// Aggregated in SQL rather than by loading every scan row: this backs a
  /// Settings card that reads on every open, and the table grows without bound.
  ///
  /// [since] is compared as an ISO-8601 string against the `createdAt` column,
  /// which [AiScanEntry.toMap] writes with `toIso8601String()`. Both sides are
  /// local-time strings in the same format, so lexicographic ordering is
  /// chronological. Passing null counts every scan ever recorded.
  Future<AiUsageSummary> getUsageSummary({DateTime? since}) async {
    final Database db = await DatabaseHelper.instance;

    // The empty string sorts below every ISO timestamp, so one bound expression
    // serves both cases and the query stays free of conditional SQL.
    final String lowerBound = since?.toIso8601String() ?? '';

    final List<Map<String, Object?>> rows = await db.rawQuery(
      '''
      SELECT providerId,
             COUNT(*) AS scans,
             SUM(promptTokens) AS promptTokens,
             SUM(completionTokens) AS completionTokens,
             SUM(
               CASE WHEN promptTokens IS NULL AND completionTokens IS NULL
                    THEN 0 ELSE 1 END
             ) AS scansWithUsage
      FROM ai_scan
      WHERE createdAt >= ?
      GROUP BY providerId
      ORDER BY scans DESC
      ''',
      <Object?>[lowerBound],
    );

    final List<AiProviderUsage> byProvider = rows
        .map(
          (Map<String, Object?> row) => AiProviderUsage(
            providerId: row['providerId'] as String?,
            scanCount: (row['scans'] as num? ?? 0).toInt(),
            scansWithUsage: (row['scansWithUsage'] as num? ?? 0).toInt(),
            usage: TokenUsage(
              // SUM over an all-NULL group is NULL, which is the honest answer:
              // those scans predate token recording rather than costing nothing.
              promptTokens: (row['promptTokens'] as num?)?.toInt(),
              completionTokens: (row['completionTokens'] as num?)?.toInt(),
            ),
          ),
        )
        .toList(growable: false);

    return AiUsageSummary(byProvider: byProvider, since: since);
  }
}

/// One provider's slice of [AiUsageSummary].
class AiProviderUsage {
  const AiProviderUsage({
    required this.providerId,
    required this.scanCount,
    required this.scansWithUsage,
    required this.usage,
  });

  /// Null for scans recorded before the provider column existed.
  final String? providerId;

  final int scanCount;

  /// How many of [scanCount] carry token figures. Below [scanCount] means the
  /// totals are a floor, not a complete count.
  final int scansWithUsage;

  final TokenUsage usage;
}

/// Aggregate AI usage over a window, broken down by provider.
class AiUsageSummary {
  const AiUsageSummary({required this.byProvider, this.since});

  final List<AiProviderUsage> byProvider;

  /// Start of the counted window; null means all time.
  final DateTime? since;

  static const AiUsageSummary empty =
      AiUsageSummary(byProvider: <AiProviderUsage>[]);

  int get scanCount =>
      byProvider.fold<int>(0, (int acc, AiProviderUsage p) => acc + p.scanCount);

  int get scansWithUsage => byProvider.fold<int>(
        0,
        (int acc, AiProviderUsage p) => acc + p.scansWithUsage,
      );

  /// Summed across providers, treating an unreported figure as absent.
  TokenUsage get usage => byProvider.fold<TokenUsage>(
        TokenUsage.unknown,
        (TokenUsage acc, AiProviderUsage p) => acc + p.usage,
      );

  /// True when at least one counted scan reported no tokens, so the totals
  /// understate real spend and the UI must say so rather than imply precision.
  bool get isPartial => scansWithUsage < scanCount;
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

class FoodDao {
  Future<int> insertFoodItem(FoodItem item) async {
    final Database db = await DatabaseHelper.instance;
    return db.insert('food', item.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<List<FoodItem>> searchFoodItems(String query, {int limit = 20}) async {
    final Database db = await DatabaseHelper.instance;
    final List<Map<String, dynamic>> maps = await db.query(
      'food',
      where: 'name LIKE ?',
      whereArgs: <Object>['%$query%'],
      orderBy: 'lastUsedAt DESC',
      limit: limit,
    );
    return maps.map(FoodItem.fromMap).toList();
  }

  Future<List<FoodItem>> getRecentFoods({int limit = 20}) async {
    final Database db = await DatabaseHelper.instance;
    final List<Map<String, dynamic>> maps = await db.query(
      'food',
      orderBy: 'lastUsedAt DESC',
      limit: limit,
    );
    return maps.map(FoodItem.fromMap).toList();
  }

  Future<void> deleteFoodItem(int id) async {
    final Database db = await DatabaseHelper.instance;
    await db.delete('food', where: 'id = ?', whereArgs: <Object>[id]);
  }
}
