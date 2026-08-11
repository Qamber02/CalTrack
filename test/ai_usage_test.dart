import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:caltracker/ai/ai_client.dart';
import 'package:caltracker/ai/provider_config.dart';
import 'package:caltracker/data/db/daos.dart';
import 'package:caltracker/data/db/database_helper.dart';
import 'package:caltracker/data/models/ai_scan_entry.dart';
import 'package:caltracker/data/models/nutrition.dart';
import 'package:caltracker/data/models/scan_result.dart';

/// Covers token accounting end to end: extraction from a provider response,
/// the nullable-vs-zero distinction that keeps an unmeasured scan from looking
/// free, and the SQL aggregate behind the Settings card.
late Directory _tempDir;

Future<Database> _openDb(String name) async {
  DatabaseHelper.overridePath = '${_tempDir.path}/$name.db';
  return DatabaseHelper.instance;
}

ScanResult _result({TokenUsage usage = TokenUsage.unknown}) => ScanResult(
      status: ScanStatus.ok,
      foods: const <DetectedFood>[],
      total: Nutrition.zero,
      notes: '',
      validationNotes: const <ValidationNote>[],
      usage: usage,
    );

/// A scan row [daysAgo] old. `createdAt` is what the aggregate filters on, so
/// the age has to be real rather than defaulted to now.
AiScanEntry _scan({
  required String hash,
  int daysAgo = 0,
  int? promptTokens,
  int? completionTokens,
  String? providerId = 'groq',
}) =>
    AiScanEntry(
      createdAt: DateTime.now().subtract(Duration(days: daysAgo)),
      imageSha256: hash,
      status: ScanStatus.ok,
      promptTokens: promptTokens,
      completionTokens: completionTokens,
      providerId: providerId,
    );

/// Serves canned `/chat/completions` bodies in order, so a scan that needs a
/// JSON repair retry can be driven end to end without a network.
class _ScriptedAdapter implements HttpClientAdapter {
  _ScriptedAdapter(this.completionBodies);

  /// One entry per `/chat/completions` call, in order.
  final List<Map<String, Object?>> completionBodies;

  int completionCalls = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    // resolveVisionModel probes this first; an empty list makes it fall back to
    // the configured model without touching the network path under test.
    if (options.path.contains('/models')) {
      return ResponseBody.fromString(
        jsonEncode(<String, Object?>{'data': <Object?>[]}),
        200,
        headers: <String, List<String>>{
          Headers.contentTypeHeader: <String>['application/json'],
        },
      );
    }

    final Map<String, Object?> body =
        completionBodies[completionCalls.clamp(0, completionBodies.length - 1)];
    completionCalls++;
    return ResponseBody.fromString(
      jsonEncode(body),
      200,
      headers: <String, List<String>>{
        Headers.contentTypeHeader: <String>['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

/// A completion body whose message content is [content], with an optional
/// usage block.
Map<String, Object?> _completion(
  String content, {
  int? promptTokens,
  int? completionTokens,
}) =>
    <String, Object?>{
      'choices': <Object?>[
        <String, Object?>{
          'message': <String, Object?>{'content': content},
        },
      ],
      if (promptTokens != null || completionTokens != null)
        'usage': <String, Object?>{
          if (promptTokens != null) 'prompt_tokens': promptTokens,
          if (completionTokens != null) 'completion_tokens': completionTokens,
        },
    };

AiClient _client(_ScriptedAdapter adapter) {
  final Dio dio = Dio(BaseOptions(baseUrl: AiProviderConfig.groq.baseUrl));
  dio.httpClientAdapter = adapter;
  return AiClient(
    config: AiProviderConfig.groq,
    apiKeyGetter: () async => 'test-key',
    visionModelGetter: () async => 'test-vision-model',
    chatModelGetter: () async => 'test-chat-model',
    dio: dio,
  );
}

const String _validScanJson = '{"status":"ok","foods":[{"name":"Apple",'
    '"estimated_grams":150,"calories":78,"protein_g":0.4,"carbs_g":21,'
    '"fat_g":0.2,"fiber_g":3.6,"confidence":0.9}],"notes":"x"}';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  setUp(() async {
    _tempDir = await Directory.systemTemp.createTemp('caltracker_usage_');
    DatabaseHelper.resetForTest();
  });

  tearDown(() async {
    DatabaseHelper.resetForTest();
    if (await _tempDir.exists()) {
      await _tempDir.delete(recursive: true);
    }
  });

  group('TokenUsage.fromResponseBody', () {
    test('reads the usage block every provider returns', () {
      final TokenUsage usage = TokenUsage.fromResponseBody(<String, Object?>{
        'choices': <Object?>[],
        'usage': <String, Object?>{
          'prompt_tokens': 1834,
          'completion_tokens': 216,
          'total_tokens': 2050,
        },
      });

      expect(usage.promptTokens, 1834);
      expect(usage.completionTokens, 216);
      // Recomputed, not read: total_tokens is the provider's own arithmetic and
      // is redundant with the two figures it sums.
      expect(usage.totalTokens, 2050);
      expect(usage.isUnknown, isFalse);
    });

    // The distinction the whole type exists for. A missing usage block means
    // "not measured"; folding it to zero would make the Settings total read as
    // authoritative while understating real spend.
    for (final (String label, Object? body) in <(String, Object?)>[
      ('no usage key', <String, Object?>{'choices': <Object?>[]}),
      ('null usage', <String, Object?>{'usage': null}),
      ('usage is not a map', <String, Object?>{'usage': 'unavailable'}),
      ('body is not a map', 'error'),
      ('body is null', null),
    ]) {
      test('reports unknown, not zero, when $label', () {
        final TokenUsage usage = TokenUsage.fromResponseBody(body);
        expect(usage.isUnknown, isTrue);
        expect(usage.promptTokens, isNull);
        expect(usage.totalTokens, isNull);
      });
    }

    test('keeps a half-reported block rather than discarding it', () {
      final TokenUsage usage = TokenUsage.fromResponseBody(<String, Object?>{
        'usage': <String, Object?>{'prompt_tokens': 900},
      });

      expect(usage.promptTokens, 900);
      expect(usage.completionTokens, isNull);
      expect(usage.isUnknown, isFalse);
      expect(
        usage.totalTokens,
        900,
        reason: 'an absent half counts as absent, not as zero',
      );
    });

    // Distinct from the "no usage block at all" cases above, which return early
    // before any field is read. Here the block is present and well-formed and a
    // single field is missing, which is the only path that reaches the
    // per-field coercion with a null.
    test('a present block with an unusable field yields null for that field',
        () {
      final TokenUsage usage = TokenUsage.fromResponseBody(<String, Object?>{
        'usage': <String, Object?>{
          'completion_tokens': 64,
          'prompt_tokens': null,
        },
      });

      expect(
        usage.promptTokens,
        isNull,
        reason: 'defaulting this to 0 would report a scan that uploaded an '
            'image as having cost no input tokens',
      );
      expect(usage.completionTokens, 64);
      expect(usage.totalTokens, 64);
    });

    test('rejects values that are not whole non-negative counts', () {
      for (final Object? bad in <Object?>[
        -5,
        1.5,
        double.nan,
        double.infinity,
        'many',
        <String>[],
      ]) {
        expect(
          TokenUsage.coerceTokenCount(bad),
          isNull,
          reason: '$bad is not a token count and must not be laundered into '
              'a running total',
        );
      }

      // A JSON number that happens to be integral, and a numeric string, are
      // both real shapes from real providers.
      expect(TokenUsage.coerceTokenCount(12.0), 12);
      expect(TokenUsage.coerceTokenCount('340'), 340);
      expect(TokenUsage.coerceTokenCount(0), 0);
    });
  });

  group('TokenUsage addition', () {
    // A repaired scan billed twice. Keeping only the retry would drop the first
    // request's image upload, which is the expensive half.
    test('sums both requests of a repair retry', () {
      const TokenUsage first =
          TokenUsage(promptTokens: 1800, completionTokens: 40);
      const TokenUsage retry =
          TokenUsage(promptTokens: 120, completionTokens: 200);

      final TokenUsage combined = first + retry;
      expect(combined.promptTokens, 1920);
      expect(combined.completionTokens, 240);
    });

    test('an unknown operand leaves the other side unchanged', () {
      const TokenUsage known =
          TokenUsage(promptTokens: 500, completionTokens: 10);

      expect((known + TokenUsage.unknown).promptTokens, 500);
      expect((TokenUsage.unknown + known).completionTokens, 10);
      expect((TokenUsage.unknown + TokenUsage.unknown).isUnknown, isTrue);
    });

    test('a partial operand does not zero the missing half', () {
      const TokenUsage promptOnly = TokenUsage(promptTokens: 100);
      const TokenUsage completionOnly = TokenUsage(completionTokens: 7);

      final TokenUsage combined = promptOnly + completionOnly;
      expect(combined.promptTokens, 100);
      expect(combined.completionTokens, 7);
    });
  });

  group('ScanResult usage round trip', () {
    test('survives toJson', () {
      final Map<String, dynamic> json = _result(
        usage: const TokenUsage(promptTokens: 1500, completionTokens: 120),
      ).toJson();

      expect(json['prompt_tokens'], 1500);
      expect(json['completion_tokens'], 120);
    });

    test('omits the keys entirely when nothing was reported', () {
      final Map<String, dynamic> json = _result().toJson();

      expect(json.containsKey('prompt_tokens'), isFalse);
      expect(
        json.containsKey('completion_tokens'),
        isFalse,
        reason: 'a serialised zero would be indistinguishable from a measured '
            'zero on the way back in',
      );
    });
  });

  group('AiScanEntry persistence', () {
    test('writes and reads both token columns and the provider', () async {
      await _openDb('columns');
      final AiScanDao dao = AiScanDao();

      final int id = await dao.insertScan(
        _scan(hash: 'abc', promptTokens: 1200, completionTokens: 90),
        _result(),
      );

      final Database db = await DatabaseHelper.instance;
      final List<Map<String, Object?>> rows =
          await db.query('ai_scan', where: 'id = ?', whereArgs: <Object?>[id]);
      final AiScanEntry stored = AiScanEntry.fromMap(rows.first);

      expect(stored.promptTokens, 1200);
      expect(stored.completionTokens, 90);
      expect(stored.providerId, 'groq');
      expect(stored.usage.totalTokens, 1290);
    });

    test('a scan with no reported usage stores null, not zero', () async {
      await _openDb('null_usage');
      final AiScanDao dao = AiScanDao();
      await dao.insertScan(_scan(hash: 'def'), _result());

      final Database db = await DatabaseHelper.instance;
      final Map<String, Object?> row = (await db.query('ai_scan')).first;

      expect(row['promptTokens'], isNull);
      expect(row['completionTokens'], isNull);
    });
  });

  group('AiScanDao.getUsageSummary', () {
    test('sums tokens and counts scans per provider', () async {
      await _openDb('summary');
      final AiScanDao dao = AiScanDao();
      await dao.insertScan(
        _scan(hash: 'a', promptTokens: 1000, completionTokens: 100),
        _result(),
      );
      await dao.insertScan(
        _scan(hash: 'b', promptTokens: 500, completionTokens: 50),
        _result(),
      );
      await dao.insertScan(
        _scan(
          hash: 'c',
          promptTokens: 2000,
          completionTokens: 300,
          providerId: 'gemini',
        ),
        _result(),
      );

      final AiUsageSummary summary = await dao.getUsageSummary();

      expect(summary.scanCount, 3);
      expect(summary.usage.promptTokens, 3500);
      expect(summary.usage.completionTokens, 450);
      expect(summary.isPartial, isFalse);

      // Ordered by scan count, so the heaviest provider leads.
      expect(summary.byProvider.first.providerId, 'groq');
      expect(summary.byProvider.first.scanCount, 2);
      expect(summary.byProvider.first.usage.promptTokens, 1500);
    });

    test('excludes scans older than the window', () async {
      await _openDb('window');
      final AiScanDao dao = AiScanDao();
      await dao.insertScan(
        _scan(hash: 'old', daysAgo: 40, promptTokens: 9999),
        _result(),
      );
      await dao.insertScan(
        _scan(hash: 'new', promptTokens: 100),
        _result(),
      );

      final AiUsageSummary summary = await dao.getUsageSummary(
        since: DateTime.now().subtract(const Duration(days: 7)),
      );

      expect(summary.scanCount, 1);
      expect(
        summary.usage.promptTokens,
        100,
        reason: 'a 40-day-old scan must not inflate this month',
      );
    });

    test('counts every scan when no window is given', () async {
      await _openDb('all_time');
      final AiScanDao dao = AiScanDao();
      await dao.insertScan(_scan(hash: 'old', daysAgo: 400), _result());
      await dao.insertScan(_scan(hash: 'new'), _result());

      expect((await dao.getUsageSummary()).scanCount, 2);
    });

    // The honesty case. Rows written before v2 have no token figures; summing
    // them as zero would present an understated total as complete.
    test('flags a window where some scans reported nothing', () async {
      await _openDb('partial');
      final AiScanDao dao = AiScanDao();
      await dao.insertScan(
        _scan(hash: 'measured', promptTokens: 800, completionTokens: 60),
        _result(),
      );
      await dao.insertScan(_scan(hash: 'unmeasured'), _result());

      final AiUsageSummary summary = await dao.getUsageSummary();

      expect(summary.scanCount, 2);
      expect(summary.scansWithUsage, 1);
      expect(summary.isPartial, isTrue);
      expect(
        summary.usage.promptTokens,
        800,
        reason: 'the measured scan still counts; the gap is disclosed '
            'separately rather than filled with a zero',
      );
    });

    test('reports unknown when no scan in the window measured anything',
        () async {
      await _openDb('none_measured');
      final AiScanDao dao = AiScanDao();
      await dao.insertScan(_scan(hash: 'x'), _result());
      await dao.insertScan(_scan(hash: 'y'), _result());

      final AiUsageSummary summary = await dao.getUsageSummary();

      expect(summary.scanCount, 2);
      expect(summary.usage.isUnknown, isTrue);
      expect(
        summary.usage.totalTokens,
        isNull,
        reason: 'SUM over all-NULL is NULL, and that is the honest answer',
      );
    });

    test('groups pre-v2 rows with no provider under a null key', () async {
      await _openDb('null_provider');
      final AiScanDao dao = AiScanDao();
      await dao.insertScan(
        _scan(hash: 'legacy', providerId: null, promptTokens: 50),
        _result(),
      );

      final AiUsageSummary summary = await dao.getUsageSummary();

      expect(summary.byProvider, hasLength(1));
      expect(summary.byProvider.first.providerId, isNull);
      expect(summary.byProvider.first.scanCount, 1);
    });

    test('an empty table is not an error', () async {
      await _openDb('empty');

      final AiUsageSummary summary = await AiScanDao().getUsageSummary();

      expect(summary.scanCount, 0);
      expect(summary.byProvider, isEmpty);
      expect(summary.usage.isUnknown, isTrue);
      expect(summary.isPartial, isFalse);
    });
  });

  group('AiClient token accounting', () {
    test('carries the reported usage onto the result', () async {
      final _ScriptedAdapter adapter = _ScriptedAdapter(<Map<String, Object?>>[
        _completion(_validScanJson, promptTokens: 1834, completionTokens: 216),
      ]);

      final ScanResult result = await _client(adapter).analyzeFoodImage(
        jpegBytes: <int>[1, 2, 3],
      );

      expect(adapter.completionCalls, 1);
      expect(result.usage.promptTokens, 1834);
      expect(result.usage.completionTokens, 216);
    });

    // The scan billed twice. Reporting only the retry would hide the first
    // request's image upload, which is the expensive half of a vision call.
    test('sums both requests when a JSON repair retry runs', () async {
      final _ScriptedAdapter adapter = _ScriptedAdapter(<Map<String, Object?>>[
        // Unparseable, so the client falls through to the repair path.
        _completion(
          'I could not produce JSON, sorry.',
          promptTokens: 1800,
          completionTokens: 40,
        ),
        _completion(_validScanJson, promptTokens: 120, completionTokens: 200),
      ]);

      final ScanResult result = await _client(adapter).analyzeFoodImage(
        jpegBytes: <int>[1, 2, 3],
      );

      expect(
        adapter.completionCalls,
        2,
        reason: 'the repair retry must actually have run for this to mean '
            'anything',
      );
      expect(result.usage.promptTokens, 1920);
      expect(result.usage.completionTokens, 240);
    });

    test('a provider that reports no usage yields unknown, not zero', () async {
      final _ScriptedAdapter adapter = _ScriptedAdapter(<Map<String, Object?>>[
        _completion(_validScanJson),
      ]);

      final ScanResult result = await _client(adapter).analyzeFoodImage(
        jpegBytes: <int>[1, 2, 3],
      );

      expect(result.usage.isUnknown, isTrue);
      expect(result.usage.promptTokens, isNull);
    });
  });

  group('schema v2', () {
    test('the new columns exist on a fresh install', () async {
      final Database db = await _openDb('fresh_v2');

      final Set<String> columns = (await db.rawQuery(
        'PRAGMA table_info(ai_scan)',
      ))
          .map((Map<String, Object?> row) => row['name'] as String)
          .toSet();

      expect(columns, containsAll(<String>['completionTokens', 'providerId']));
      expect(
        (await db.rawQuery('PRAGMA user_version')).first['user_version'],
        DatabaseHelper.latestVersion,
      );
    });
  });
}
