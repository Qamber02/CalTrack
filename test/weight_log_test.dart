import 'dart:io';

import 'package:caltracker/data/db/daos.dart';
import 'package:caltracker/data/db/database_helper.dart';
import 'package:caltracker/data/models/log_entries.dart';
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
    _tempDir = Directory.systemTemp.createTempSync('weight_log_test_');
  });

  tearDownAll(() {
    DatabaseHelper.resetForTest();
    if (_tempDir.existsSync()) _tempDir.deleteSync(recursive: true);
  });

  setUp(() async {
    DatabaseHelper.resetForTest();
  });

  group('LogsDao.weightLog', () {
    test('logs weight entries and queries them in descending date order', () async {
      await _openDb('test1');
      final LogsDao dao = LogsDao();

      await dao.logWeight('2026-08-01', 75.0);
      await dao.logWeight('2026-08-05', 74.2);
      await dao.logWeight('2026-08-10', 73.8);

      final List<WeightLog> logs = await dao.getWeightLogs();

      expect(logs, hasLength(3));
      expect(logs[0].date, '2026-08-10');
      expect(logs[0].weightKg, 73.8);
      expect(logs[1].date, '2026-08-05');
      expect(logs[2].date, '2026-08-01');
    });

    test('replaces an existing entry for the same date', () async {
      await _openDb('test2');
      final LogsDao dao = LogsDao();

      await dao.logWeight('2026-08-10', 75.0);
      await dao.logWeight('2026-08-10', 74.5);

      final List<WeightLog> logs = await dao.getWeightLogs();

      expect(logs, hasLength(1));
      expect(logs.first.weightKg, 74.5);
    });

    test('deletes a weight log by id', () async {
      await _openDb('test3');
      final LogsDao dao = LogsDao();

      await dao.logWeight('2026-08-10', 74.5);
      final List<WeightLog> logs = await dao.getWeightLogs();
      expect(logs, hasLength(1));

      await dao.deleteWeightLog(logs.first.id!);
      final List<WeightLog> afterDelete = await dao.getWeightLogs();

      expect(afterDelete, isEmpty);
    });
  });
}
