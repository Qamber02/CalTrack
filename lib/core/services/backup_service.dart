import 'dart:convert';
import 'package:sqflite/sqflite.dart';
import '../../data/db/database_helper.dart';

abstract final class BackupService {
  /// Exports all database tables to a formatted JSON string.
  static Future<String> exportToJson() async {
    final Database db = await DatabaseHelper.instance;
    final Map<String, Object?> exportMap = <String, Object?>{
      'version': 1,
      'exportedAt': DateTime.now().toIso8601String(),
      'profile': await db.query('profile'),
      'daily_goal': await db.query('daily_goal'),
      'meal': await db.query('meal'),
      'food_entry': await db.query('food_entry'),
      'weight_log': await db.query('weight_log'),
      'water_log': await db.query('water_log'),
      'food': await db.query('food'),
    };

    return const JsonEncoder.withIndent('  ').convert(exportMap);
  }

  /// Restores database tables from a valid JSON string.
  /// Returns the total count of imported records.
  static Future<int> importFromJson(String jsonStr) async {
    final dynamic decoded = jsonDecode(jsonStr);
    if (decoded is! Map<String, dynamic> || !decoded.containsKey('version')) {
      throw const FormatException('Invalid backup file format');
    }

    final Database db = await DatabaseHelper.instance;
    int importedCount = 0;

    await db.transaction((Transaction txn) async {
      final List<String> tables = <String>[
        'profile',
        'daily_goal',
        'meal',
        'food_entry',
        'weight_log',
        'water_log',
        'food',
      ];

      for (final String table in tables) {
        if (decoded.containsKey(table) && decoded[table] is List) {
          await txn.delete(table);
          final List<dynamic> rows = decoded[table] as List<dynamic>;
          for (final dynamic row in rows) {
            if (row is Map<String, dynamic>) {
              await txn.insert(table, row);
              importedCount++;
            }
          }
        }
      }
    });

    return importedCount;
  }
}
