import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:caltracker/ai/validate_nutrition.dart';
import 'package:caltracker/data/db/daos.dart';
import 'package:caltracker/data/db/database_helper.dart';
import 'package:caltracker/data/models/ai_scan_entry.dart';
import 'package:caltracker/data/models/nutrition.dart';
import 'package:caltracker/data/models/scan_result.dart';

/// Covers the duplicate-image cache: the hash lookup, the decoder that had to be
/// written before a stored result could be read at all, and the re-validation
/// that keeps a replayed result from being trusted verbatim.
late Directory _tempDir;

Future<Database> _openDb(String name) async {
  DatabaseHelper.overridePath = '${_tempDir.path}/$name.db';
  return DatabaseHelper.instance;
}

DetectedFood _food({
  String name = 'Grilled chicken',
  double grams = 150,
  double calories = 248,
  double protein = 46.5,
  double carbs = 0,
  double fat = 5.4,
  double fiber = 0,
  double confidence = 0.9,
}) =>
    DetectedFood(
      name: name,
      estimatedGrams: grams,
      nutrition: Nutrition(
        calories: calories,
        proteinG: protein,
        carbsG: carbs,
        fatG: fat,
        fiberG: fiber,
      ),
      confidence: confidence,
    );

ScanResult _result({
  List<DetectedFood>? foods,
  ScanStatus status = ScanStatus.ok,
  String notes = 'Estimated from visible portion size.',
}) {
  final List<DetectedFood> items = foods ?? <DetectedFood>[_food()];
  return ScanResult(
    status: status,
    foods: items,
    total: items.fold<Nutrition>(
      Nutrition.zero,
      (Nutrition acc, DetectedFood f) => acc + f.nutrition,
    ),
    notes: notes,
    validationNotes: const <ValidationNote>[],
    modelId: 'test-vision',
    providerId: 'groq',
    providerName: 'Groq',
  );
}

AiScanEntry _entry({
  required String hash,
  ScanStatus status = ScanStatus.ok,
  int daysAgo = 0,
  String? providerId = 'groq',
}) =>
    AiScanEntry(
      createdAt: DateTime.now().subtract(Duration(days: daysAgo)),
      imageSha256: hash,
      status: status,
      providerId: providerId,
    );

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  setUp(() async {
    _tempDir = await Directory.systemTemp.createTemp('caltracker_dupe_');
    DatabaseHelper.resetForTest();
  });

  tearDown(() async {
    DatabaseHelper.resetForTest();
    if (await _tempDir.exists()) {
      await _tempDir.delete(recursive: true);
    }
  });

  group('ScanResult.decode', () {
    test('round-trips a result through encode', () {
      final ScanResult original = _result();
      final ScanResult? decoded = ScanResult.decode(original.encode());

      expect(decoded, isNotNull);
      expect(decoded!.status, ScanStatus.ok);
      expect(decoded.foods, hasLength(1));
      expect(decoded.foods.first.name, 'Grilled chicken');
      expect(decoded.foods.first.estimatedGrams, 150);
      expect(decoded.notes, 'Estimated from visible portion size.');
      expect(decoded.modelId, 'test-vision');
      expect(decoded.providerName, 'Groq');
    });

    test('recomputes the total instead of trusting the stored one', () {
      // A stored total that disagrees with its own items — from a hand-edited
      // row or an older serialisation — must not survive the round trip.
      final Map<String, dynamic> tampered = _result().toJson();
      tampered['total'] = <String, dynamic>{'calories': 99999.0};

      final ScanResult decoded = ScanResult.fromJson(tampered);

      expect(decoded.total.calories, closeTo(248, 0.01));
    });

    test('comes back with no validation notes, because none were stored', () {
      // toJson never serialised validationNotes. This is the fact that makes
      // re-validation mandatory rather than merely tidy: a verbatim replay
      // presents corrected numbers as though the model produced them.
      final ScanResult withNotes = _result().copyWith(
        validationNotes: const <ValidationNote>[
          ValidationNote('Grilled chicken', 'Calories recomputed'),
        ],
      );

      expect(withNotes.encode(), isNot(contains('recomputed')));
      expect(ScanResult.decode(withNotes.encode())!.validationNotes, isEmpty);
    });

    // A cache miss must never become a scan failure, so every unusable input
    // returns null rather than throwing.
    for (final (String label, String? source) in <(String, String?)>[
      ('null', null),
      ('empty', ''),
      ('not JSON', 'not json at all'),
      ('a JSON array', '[1,2,3]'),
      ('a JSON string', '"just text"'),
      ('truncated', '{"status":"ok","foods":['),
    ]) {
      test('returns null for $label input', () {
        expect(ScanResult.decode(source), isNull);
      });
    }

    test('tolerates a result whose foods list is missing or malformed', () {
      expect(ScanResult.decode('{"status":"ok"}')!.foods, isEmpty);
      expect(ScanResult.decode('{"foods":"nope"}')!.foods, isEmpty);
      expect(
        ScanResult.decode('{"foods":[1,2,"three"]}')!.foods,
        isEmpty,
        reason: 'non-object entries are skipped, not coerced into foods',
      );
    });
  });

  group('AiScanDao.findReusableScanByHash', () {
    test('finds a stored scan and returns its result JSON', () async {
      await _openDb('hit');
      final AiScanDao dao = AiScanDao();
      final ScanResult stored = _result();
      await dao.insertScan(_entry(hash: 'hash-a'), stored);

      final AiScanEntry? found = await dao.findReusableScanByHash('hash-a');

      expect(found, isNotNull);
      expect(found!.imageSha256, 'hash-a');
      expect(
        found.resultJson,
        isNotNull,
        reason: 'every other read of this table left resultJson null, which is '
            'what made stored results unreadable',
      );
      expect(ScanResult.decode(found.resultJson)!.foods, hasLength(1));
    });

    test('returns null for an image never scanned', () async {
      await _openDb('miss');
      final AiScanDao dao = AiScanDao();
      await dao.insertScan(_entry(hash: 'hash-a'), _result());

      expect(await dao.findReusableScanByHash('hash-b'), isNull);
    });

    test('returns null for an empty hash rather than matching a row', () async {
      await _openDb('empty_hash');
      await AiScanDao().insertScan(_entry(hash: ''), _result());

      expect(await AiScanDao().findReusableScanByHash(''), isNull);
    });

    // Replaying "I cannot identify this" would hand back the refusal the user is
    // retrying, which is worse than spending the request.
    for (final ScanStatus status in <ScanStatus>[
      ScanStatus.unidentifiable,
      ScanStatus.lowConfidence,
    ]) {
      test('does not offer a ${status.wire} scan for reuse', () async {
        await _openDb('status_${status.wire}');
        final AiScanDao dao = AiScanDao();
        await dao.insertScan(
          _entry(hash: 'hash-a', status: status),
          _result(status: status),
        );

        expect(await dao.findReusableScanByHash('hash-a'), isNull);
      });
    }

    test('returns the most recent scan when the image was scanned twice',
        () async {
      await _openDb('most_recent');
      final AiScanDao dao = AiScanDao();
      await dao.insertScan(
        _entry(hash: 'hash-a', daysAgo: 5),
        _result(foods: <DetectedFood>[_food(name: 'Older reading')]),
      );
      await dao.insertScan(
        _entry(hash: 'hash-a'),
        _result(foods: <DetectedFood>[_food(name: 'Newer reading')]),
      );

      final AiScanEntry? found = await dao.findReusableScanByHash('hash-a');
      final ScanResult decoded = ScanResult.decode(found!.resultJson)!;

      expect(decoded.foods.first.name, 'Newer reading');
    });

    test('ignores a scan row whose result row is missing', () async {
      await _openDb('orphan');
      final Database db = await DatabaseHelper.instance;
      // Written directly: insertScan always writes both rows, so an ai_scan
      // without its ai_scan_result only arises from an interrupted write.
      await db.insert('ai_scan', _entry(hash: 'hash-a').toMap());

      expect(await AiScanDao().findReusableScanByHash('hash-a'), isNull);
    });
  });

  group('revalidateStoredResult', () {
    // The guarantee, as one testable unit: stored numbers are re-checked, not
    // trusted. Without it a row that predates a validator change — or one
    // edited on disk — would render as authoritative.
    test('corrects physically impossible stored numbers', () {
      // 900 kcal in 10 g is 90 kcal/g, ten times the density of pure fat.
      final String stored = _result(
        foods: <DetectedFood>[
          _food(
            name: 'Impossible snack',
            grams: 10,
            calories: 900,
            protein: 1,
            carbs: 1,
            fat: 1,
          ),
        ],
      ).encode();

      // Decoding alone preserves the impossible figure...
      expect(ScanResult.decode(stored)!.foods.first.nutrition.calories, 900);

      // ...and re-validation is what rejects it.
      final ScanResult? replayed = revalidateStoredResult(stored);

      expect(replayed, isNotNull);
      expect(
        replayed!.foods.first.nutrition.calories,
        lessThan(900),
        reason: 'a replayed result must clear the same physical checks as a '
            'fresh one',
      );
      expect(
        replayed.validationNotes,
        isNotEmpty,
        reason: 'the correction has to be disclosed, exactly as on a live scan',
      );
    });

    test('restores the disclosures that serialisation dropped', () {
      // toJson never wrote validationNotes, so the only way a replayed result
      // can carry them is by regenerating them here.
      final String stored = _result(
        foods: <DetectedFood>[
          // Atwater drift: 4*10 + 4*10 + 9*10 = 170 kcal, not 600.
          _food(
            name: 'Drifting macros',
            grams: 200,
            calories: 600,
            protein: 10,
            carbs: 10,
            fat: 10,
          ),
        ],
      ).encode();

      expect(stored, isNot(contains('validation')));

      final ScanResult? replayed = revalidateStoredResult(stored);

      expect(replayed!.validationNotes, isNotEmpty);
      expect(replayed.foods.first.wasAdjusted, isTrue);
    });

    test('leaves an already-valid result unchanged and note-free', () {
      // Idempotency: replaying repeatedly must not accumulate corrections or
      // drift the numbers.
      final ScanResult? once = revalidateStoredResult(_result().encode());
      final ScanResult? twice = revalidateStoredResult(once!.encode());

      expect(once.validationNotes, isEmpty);
      expect(twice!.validationNotes, isEmpty);
      expect(twice.total.calories, closeTo(once.total.calories, 0.01));
      expect(twice.foods.first.estimatedGrams, once.foods.first.estimatedGrams);
    });

    // Every unusable input is a cache miss, never a scan failure.
    for (final (String label, String? source) in <(String, String?)>[
      ('null', null),
      ('empty', ''),
      ('unparseable', 'not json'),
      ('a JSON array', '[]'),
    ]) {
      test('returns null for $label rather than throwing', () {
        expect(revalidateStoredResult(source), isNull);
      });
    }

    test('returns null when validation empties the result', () {
      // Zero grams and zero calories carries no information, so the validator
      // drops the item and the scan has nothing left to replay.
      final String stored = _result(
        foods: <DetectedFood>[
          _food(
            name: 'Nothing',
            grams: 0,
            calories: 0,
            protein: 0,
            carbs: 0,
            fat: 0,
          ),
        ],
      ).encode();

      expect(
        revalidateStoredResult(stored),
        isNull,
        reason: 'an empty replay must fall through to a real scan, not present '
            'an empty result as a cache hit',
      );
    });
  });

  group('schema v3', () {
    test('indexes imageSha256 on a fresh install', () async {
      final Database db = await _openDb('fresh_v3');

      final List<Map<String, Object?>> indexes = await db.rawQuery(
        "SELECT name, tbl_name FROM sqlite_master WHERE type = 'index'",
      );
      final Set<String> names =
          indexes.map((Map<String, Object?> r) => r['name'] as String).toSet();

      expect(names, contains('idx_ai_scan_sha'));
      expect(names, contains('idx_ai_scan_result_scan'));
      expect(
        (await db.rawQuery('PRAGMA user_version')).first['user_version'],
        DatabaseHelper.latestVersion,
      );
    });

    test('the lookup uses both indexes rather than scanning a table', () async {
      final Database db = await _openDb('index_used');

      final List<Map<String, Object?>> plan = await db.rawQuery(
        'EXPLAIN QUERY PLAN '
        'SELECT s.*, r.resultJson FROM ai_scan s '
        'INNER JOIN ai_scan_result r ON r.scanId = s.id '
        'WHERE s.imageSha256 = ? AND s.status = ? '
        'ORDER BY s.createdAt DESC, s.id DESC LIMIT 1',
        <Object?>['hash-a', 'ok'],
      );
      final String detail = plan
          .map((Map<String, Object?> row) => row['detail'] as String? ?? '')
          .join(' ');

      expect(
        detail,
        contains('idx_ai_scan_sha'),
        reason: 'without this the lookup scans every scan ever taken, on the '
            'latency path of a feature meant to save time',
      );
      expect(
        detail,
        contains('idx_ai_scan_result_scan'),
        reason: 'SQLite does not index foreign keys, and without this the join '
            'drives from ai_scan_result — one JSON blob per scan — which makes '
            'the hash index above useless for this query',
      );
      expect(
        detail,
        isNot(contains('SCAN r')),
        reason: 'a full scan of the stored results is the plan this index '
            'exists to prevent',
      );
    });
  });
}
