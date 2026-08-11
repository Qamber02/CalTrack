import 'dart:convert';

import 'package:caltracker/ai/ai_client.dart';
import 'package:caltracker/ai/ai_router.dart';
import 'package:caltracker/ai/errors.dart';
import 'package:caltracker/ai/provider_config.dart';
import 'package:caltracker/data/models/scan_result.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

/// A scripted transport. Each provider gets a queue of outcomes, so a test can
/// say "Groq 429, then Gemini succeeds" without touching the network.
class _ScriptedAdapter implements HttpClientAdapter {
  _ScriptedAdapter(this.responses);

  /// Keyed by base-URL host fragment.
  final Map<String, List<Object>> responses;

  /// Every chat/completions call made, in order, as provider ids.
  final List<String> calls = <String>[];

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final String host = options.uri.host;
    final String provider = switch (host) {
      'api.groq.com' => 'groq',
      'generativelanguage.googleapis.com' => 'gemini',
      'openrouter.ai' => 'openrouter',
      _ => 'unknown',
    };

    // The model probe is incidental to these tests; always let it succeed
    // with an empty listing so resolveVisionModel falls back to the configured
    // model without contributing to the call log.
    if (options.path.contains('models')) {
      return ResponseBody.fromString(
        jsonEncode(<String, dynamic>{'data': <dynamic>[]}),
        200,
        headers: <String, List<String>>{
          Headers.contentTypeHeader: <String>[Headers.jsonContentType],
        },
      );
    }

    calls.add(provider);

    final List<Object> queue = responses[provider] ?? <Object>[];
    if (queue.isEmpty) {
      throw DioException(
        requestOptions: options,
        type: DioExceptionType.badResponse,
        response: Response<dynamic>(requestOptions: options, statusCode: 500),
      );
    }

    final Object outcome = queue.removeAt(0);
    if (outcome is int) {
      throw DioException(
        requestOptions: options,
        type: DioExceptionType.badResponse,
        response: Response<dynamic>(
          requestOptions: options,
          statusCode: outcome,
        ),
      );
    }
    if (outcome is DioExceptionType) {
      throw DioException(requestOptions: options, type: outcome);
    }

    return ResponseBody.fromString(
      outcome as String,
      200,
      headers: <String, List<String>>{
        Headers.contentTypeHeader: <String>[Headers.jsonContentType],
      },
    );
  }
}

String _okScan({String name = 'Grilled chicken'}) => jsonEncode(
      <String, dynamic>{
        'choices': <dynamic>[
          <String, dynamic>{
            'message': <String, dynamic>{
              'content': jsonEncode(<String, dynamic>{
                'status': 'ok',
                'foods': <dynamic>[
                  <String, dynamic>{
                    'name': name,
                    'estimated_grams': 150,
                    'calories': 248,
                    'protein_g': 46,
                    'carbs_g': 0,
                    'fat_g': 5,
                    'fiber_g': 0,
                    'confidence': 0.9,
                  },
                ],
                'notes': 'Estimated from visible portion size.',
              }),
            },
          },
        ],
      },
    );

/// An unidentifiable response — a correct, honest refusal.
String get _unidentifiableScan => jsonEncode(
      <String, dynamic>{
        'choices': <dynamic>[
          <String, dynamic>{
            'message': <String, dynamic>{
              'content': jsonEncode(<String, dynamic>{
                'status': 'unidentifiable',
                'foods': <dynamic>[],
                'notes': '',
                'clarifying_question': 'What is in this dish?',
              }),
            },
          },
        ],
      },
    );

AiRouter _router(
  _ScriptedAdapter adapter, {
  Set<AiProvider> configured = const <AiProvider>{
    AiProvider.groq,
    AiProvider.gemini,
    AiProvider.openRouter,
  },
  List<AiProvider> chain = const <AiProvider>[
    AiProvider.groq,
    AiProvider.gemini,
    AiProvider.openRouter,
  ],
}) {
  final Map<AiProvider, AiClient> clients = <AiProvider, AiClient>{};

  for (final AiProvider provider in AiProvider.values) {
    final Dio dio = Dio(BaseOptions(baseUrl: provider.config.baseUrl))
      ..httpClientAdapter = adapter;

    clients[provider] = AiClient(
      config: provider.config,
      apiKeyGetter: () async =>
          configured.contains(provider) ? 'test-key-${provider.id}' : null,
      visionModelGetter: () async => provider.config.defaultVisionModel,
      chatModelGetter: () async => provider.config.defaultChatModel,
      dio: dio,
    );
  }

  return AiRouter(clients: clients, chain: chain);
}

void main() {
  final List<int> bytes = List<int>.filled(64, 7);

  group('AiRouter fallback', () {
    test('uses the preferred provider when it succeeds', () async {
      final _ScriptedAdapter adapter = _ScriptedAdapter(<String, List<Object>>{
        'groq': <Object>[_okScan()],
      });

      final ScanResult result =
          await _router(adapter).analyzeFoodImage(jpegBytes: bytes);

      expect(result.status, ScanStatus.ok);
      expect(result.providerId, 'groq');
      expect(adapter.calls, <String>['groq']);
    });

    test('advances to the next provider on rate limit', () async {
      final _ScriptedAdapter adapter = _ScriptedAdapter(<String, List<Object>>{
        'groq': <Object>[429],
        'gemini': <Object>[_okScan()],
      });

      final ScanResult result =
          await _router(adapter).analyzeFoodImage(jpegBytes: bytes);

      expect(result.providerId, 'gemini');
      expect(result.providerName, 'Gemini');
      expect(adapter.calls, <String>['groq', 'gemini']);
    });

    test('advances on a server error and an invalid key', () async {
      final _ScriptedAdapter adapter = _ScriptedAdapter(<String, List<Object>>{
        'groq': <Object>[500],
        'gemini': <Object>[401],
        'openrouter': <Object>[_okScan()],
      });

      final ScanResult result =
          await _router(adapter).analyzeFoodImage(jpegBytes: bytes);

      expect(result.providerId, 'openrouter');
      expect(adapter.calls, <String>['groq', 'gemini', 'openrouter']);
    });

    test('does NOT retry other providers when the device is offline', () async {
      // Every provider would fail identically, and each attempt costs another
      // connect timeout plus a re-upload of the image.
      final _ScriptedAdapter adapter = _ScriptedAdapter(<String, List<Object>>{
        'groq': <Object>[DioExceptionType.connectionError],
        'gemini': <Object>[_okScan()],
      });

      await expectLater(
        _router(adapter).analyzeFoodImage(jpegBytes: bytes),
        throwsA(
          isA<AiFailure>()
              .having((AiFailure f) => f.kind, 'kind', AiFailureKind.noNetwork),
        ),
      );

      expect(adapter.calls, <String>['groq']);
    });

    test('does NOT re-roll an honest "unidentifiable" answer', () async {
      // Retrying until some provider guesses confidently would invert the
      // entire premise of the app.
      final _ScriptedAdapter adapter = _ScriptedAdapter(<String, List<Object>>{
        'groq': <Object>[_unidentifiableScan],
        'gemini': <Object>[_okScan()],
      });

      final ScanResult result =
          await _router(adapter).analyzeFoodImage(jpegBytes: bytes);

      expect(result.status, ScanStatus.unidentifiable);
      expect(result.providerId, 'groq');
      expect(adapter.calls, <String>['groq']);
    });

    test('skips providers with no key without failing', () async {
      final _ScriptedAdapter adapter = _ScriptedAdapter(<String, List<Object>>{
        'openrouter': <Object>[_okScan()],
      });

      final ScanResult result = await _router(
        adapter,
        configured: <AiProvider>{AiProvider.openRouter},
      ).analyzeFoodImage(jpegBytes: bytes);

      expect(result.providerId, 'openrouter');
      expect(adapter.calls, <String>['openrouter']);
    });

    test('reports missingApiKey when nothing is configured', () async {
      final _ScriptedAdapter adapter = _ScriptedAdapter(<String, List<Object>>{});

      await expectLater(
        _router(adapter, configured: <AiProvider>{})
            .analyzeFoodImage(jpegBytes: bytes),
        throwsA(
          isA<AiFailure>().having(
            (AiFailure f) => f.kind,
            'kind',
            AiFailureKind.missingApiKey,
          ),
        ),
      );
      expect(adapter.calls, isEmpty);
    });

    test('surfaces the FIRST failure when every provider fails', () async {
      // The preferred provider's verdict is the one the user cares about.
      final _ScriptedAdapter adapter = _ScriptedAdapter(<String, List<Object>>{
        'groq': <Object>[401],
        'gemini': <Object>[500],
        'openrouter': <Object>[500],
      });

      await expectLater(
        _router(adapter).analyzeFoodImage(jpegBytes: bytes),
        throwsA(
          isA<AiFailure>().having(
            (AiFailure f) => f.kind,
            'kind',
            AiFailureKind.invalidApiKey,
          ),
        ),
      );

      expect(adapter.calls, <String>['groq', 'gemini', 'openrouter']);
    });

    test('honours a custom chain order', () async {
      final _ScriptedAdapter adapter = _ScriptedAdapter(<String, List<Object>>{
        'gemini': <Object>[_okScan()],
      });

      final ScanResult result = await _router(
        adapter,
        chain: <AiProvider>[
          AiProvider.gemini,
          AiProvider.groq,
          AiProvider.openRouter,
        ],
      ).analyzeFoodImage(jpegBytes: bytes);

      expect(result.providerId, 'gemini');
      expect(adapter.calls.first, 'gemini');
    });

    test('reports each provider as it is attempted', () async {
      final _ScriptedAdapter adapter = _ScriptedAdapter(<String, List<Object>>{
        'groq': <Object>[429],
        'gemini': <Object>[_okScan()],
      });

      final List<(String, bool)> seen = <(String, bool)>[];
      await _router(adapter).analyzeFoodImage(
        jpegBytes: bytes,
        onProviderChange: (AiProvider p, bool isFallback) =>
            seen.add((p.id, isFallback)),
      );

      expect(seen, <(String, bool)>[('groq', false), ('gemini', true)]);
    });

    test('a cancelled scan stops immediately', () async {
      final _ScriptedAdapter adapter = _ScriptedAdapter(<String, List<Object>>{
        'groq': <Object>[DioExceptionType.cancel],
        'gemini': <Object>[_okScan()],
      });

      await expectLater(
        _router(adapter).analyzeFoodImage(jpegBytes: bytes),
        throwsA(
          isA<AiFailure>()
              .having((AiFailure f) => f.kind, 'kind', AiFailureKind.cancelled),
        ),
      );
      expect(adapter.calls, <String>['groq']);
    });
  });

  group('AiRouter configuration', () {
    test('configuredChain only lists providers with keys', () async {
      final _ScriptedAdapter adapter = _ScriptedAdapter(<String, List<Object>>{});
      final AiRouter router = _router(
        adapter,
        configured: <AiProvider>{AiProvider.gemini},
      );

      expect(await router.configuredChain(), <AiProvider>[AiProvider.gemini]);
      expect(await router.hasAnyConfiguredProvider, isTrue);
    });

    test('testConnection explains a missing key', () async {
      final _ScriptedAdapter adapter = _ScriptedAdapter(<String, List<Object>>{});
      final AiConnectionTestResult result = await _router(
        adapter,
        configured: <AiProvider>{},
      ).testConnection(AiProvider.groq);

      expect(result.ok, isFalse);
      expect(result.summary.toLowerCase(), contains('no api key'));
    });
  });

  group('Scan result validation', () {
    test('AI numbers are validated before they reach the caller', () async {
      // 5000 kcal from 10g is physically impossible; the validator must correct
      // it rather than let it through.
      final String absurd = jsonEncode(<String, dynamic>{
        'choices': <dynamic>[
          <String, dynamic>{
            'message': <String, dynamic>{
              'content': jsonEncode(<String, dynamic>{
                'status': 'ok',
                'foods': <dynamic>[
                  <String, dynamic>{
                    'name': 'Impossible snack',
                    'estimated_grams': 10,
                    'calories': 5000,
                    'protein_g': 1,
                    'carbs_g': 1,
                    'fat_g': 1,
                    'confidence': 0.9,
                  },
                ],
                'notes': '',
              }),
            },
          },
        ],
      });

      final _ScriptedAdapter adapter = _ScriptedAdapter(<String, List<Object>>{
        'groq': <Object>[absurd],
      });

      final ScanResult result =
          await _router(adapter).analyzeFoodImage(jpegBytes: bytes);

      expect(result.validationNotes, isNotEmpty);
      if (result.foods.isNotEmpty) {
        expect(result.foods.first.nutrition.calories, lessThan(5000));
      }
    });

    test('stages are reported in pipeline order', () async {
      final _ScriptedAdapter adapter = _ScriptedAdapter(<String, List<Object>>{
        'groq': <Object>[_okScan()],
      });

      final List<String> stages = <String>[];
      await _router(adapter).analyzeFoodImage(
        jpegBytes: bytes,
        onStageChange: stages.add,
      );

      expect(stages, containsAllInOrder(kScanStages));
    });

    test('fallback sets isFallback=true and records fallbackReason on ScanResult', () async {
      final _ScriptedAdapter adapter = _ScriptedAdapter(<String, List<Object>>{
        'groq': <Object>[429],
        'gemini': <Object>[_okScan()],
      });

      final ScanResult result =
          await _router(adapter).analyzeFoodImage(jpegBytes: bytes);

      expect(result.isFallback, isTrue);
      expect(result.fallbackReason, contains('Fell back from Groq'));
      expect(result.fallbackReason, contains('Gemini'));
    });
  });

  group('AiRouter.streamChatResponse', () {
    test('reports provider changes and handles chat fallback across providers', () async {
      const String sseChunk = 'data: {"choices":[{"delta":{"content":"Hello"}}]}\n\n';

      final _ScriptedAdapter adapter = _ScriptedAdapter(<String, List<Object>>{
        'groq': <Object>[429],
        'gemini': <Object>[sseChunk],
      });

      final List<(String, bool)> providerCalls = <(String, bool)>[];
      final Stream<String> stream = _router(adapter).streamChatResponse(
        conversationHistory: <Map<String, String>>[
          <String, String>{'role': 'user', 'content': 'Hi'},
        ],
        contextBlock: 'Context',
        onProviderChange: (AiProvider p, bool isFallback) {
          providerCalls.add((p.id, isFallback));
        },
      );

      final List<String> chunks = await stream.toList();

      expect(chunks, isNotEmpty);
      expect(providerCalls, <(String, bool)>[('groq', false), ('gemini', true)]);
    });
  });
}
