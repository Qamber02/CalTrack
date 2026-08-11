import 'dart:io';

import 'package:caltracker/ai/ai_client.dart';
import 'package:caltracker/ai/errors.dart';
import 'package:caltracker/ai/provider_config.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('AiModelInfo vision detection', () {
    test('Groq: max_file_size marks a model image-capable', () {
      final AiModelInfo model = AiModelInfo.fromJson(
        const <String, dynamic>{
          'id': 'meta-llama/llama-4-scout-17b-16e-instruct',
          'active': true,
          'max_file_size': 20971520,
        },
        AiProviderConfig.groq,
      );

      expect(model.id, 'meta-llama/llama-4-scout-17b-16e-instruct');
      expect(model.isVision, isTrue);
      expect(model.active, isTrue);
    });

    test('Groq: a text-only chat model is not image-capable', () {
      final AiModelInfo model = AiModelInfo.fromJson(
        const <String, dynamic>{'id': 'openai/gpt-oss-120b', 'active': true},
        AiProviderConfig.groq,
      );

      expect(model.isVision, isFalse);
    });

    test('Groq: inactive models are reported inactive', () {
      final AiModelInfo model = AiModelInfo.fromJson(
        const <String, dynamic>{'id': 'openai/gpt-oss-120b', 'active': false},
        AiProviderConfig.groq,
      );

      expect(model.active, isFalse);
    });

    test('OpenRouter: reads architecture.input_modalities', () {
      final AiModelInfo vision = AiModelInfo.fromJson(
        const <String, dynamic>{
          'id': 'google/gemini-2.5-flash',
          'architecture': <String, dynamic>{
            'input_modalities': <String>['text', 'image'],
          },
        },
        AiProviderConfig.openRouter,
      );

      expect(vision.isVision, isTrue);
      // Absent `active` means present-implies-available on this provider.
      expect(vision.active, isTrue);
    });

    test('OpenRouter: a text-only qwen model is NOT treated as vision', () {
      // The old Groq-specific heuristic matched any id containing "qwen",
      // which misclassifies a large part of OpenRouter's catalogue.
      final AiModelInfo model = AiModelInfo.fromJson(
        const <String, dynamic>{
          'id': 'qwen/qwen-2.5-72b-instruct',
          'architecture': <String, dynamic>{
            'input_modalities': <String>['text'],
          },
        },
        AiProviderConfig.openRouter,
      );

      expect(model.isVision, isFalse);
    });

    test('OpenRouter: falls back to legacy modality string', () {
      final AiModelInfo model = AiModelInfo.fromJson(
        const <String, dynamic>{
          'id': 'some/model',
          'architecture': <String, dynamic>{'modality': 'text+image->text'},
        },
        AiProviderConfig.openRouter,
      );

      expect(model.isVision, isTrue);
    });

    test('OpenRouter: missing architecture is not vision', () {
      final AiModelInfo model = AiModelInfo.fromJson(
        const <String, dynamic>{'id': 'some/model'},
        AiProviderConfig.openRouter,
      );

      expect(model.isVision, isFalse);
    });

    test('Gemini: matches multimodal families by name', () {
      final AiModelInfo model = AiModelInfo.fromJson(
        const <String, dynamic>{'id': 'gemini-2.5-flash'},
        AiProviderConfig.gemini,
      );

      expect(model.isVision, isTrue);
    });

    test('Gemini: excludes embedding and media-generation models', () {
      for (final String id in <String>[
        'gemini-embedding-001',
        'imagen-3.0-generate',
        'veo-2.0',
      ]) {
        final AiModelInfo model = AiModelInfo.fromJson(
          <String, dynamic>{'id': id},
          AiProviderConfig.gemini,
        );
        expect(model.isVision, isFalse, reason: '$id must not accept images');
      }
    });

    test('handles a malformed entry without throwing', () {
      final AiModelInfo model = AiModelInfo.fromJson(
        const <String, dynamic>{},
        AiProviderConfig.groq,
      );

      expect(model.id, isEmpty);
    });
  });

  group('Provider configuration', () {
    test('every provider has a distinct id, base URL and defaults', () {
      final Set<String> ids = <String>{};
      final Set<String> urls = <String>{};

      for (final AiProviderConfig config in AiProviderConfig.all) {
        expect(config.baseUrl, startsWith('https://'));
        expect(config.defaultVisionModel, isNotEmpty);
        expect(config.defaultChatModel, isNotEmpty);
        ids.add(config.id);
        urls.add(config.baseUrl);
      }

      expect(ids.length, AiProviderConfig.all.length);
      expect(urls.length, AiProviderConfig.all.length);
    });

    test('id round-trips through fromId', () {
      for (final AiProvider provider in AiProvider.values) {
        expect(AiProviderX.fromId(provider.id), provider);
      }
      expect(AiProviderX.fromId('nope'), isNull);
      expect(AiProviderX.fromId(null), isNull);
    });
  });

  group('AiFailure.redact', () {
    test('scrubs every supported provider key format', () {
      const Map<String, String> secrets = <String, String>{
        'gsk_ABCdef123456789ghiJKL': 'gsk_',
        'AIzaSyD-1234567890abcdefghijklmnopqrstuv': 'AIza',
        'sk-or-v1-0123456789abcdef0123456789abcdef': 'sk-or-v1-',
      };

      for (final MapEntry<String, String> entry in secrets.entries) {
        final AiFailure failure = AiFailure(
          AiFailureKind.unknown,
          detail: 'auth failed with key ${entry.key}',
        );
        final String redacted = failure.redact();

        expect(
          redacted.contains(entry.key),
          isFalse,
          reason: 'raw key must never survive redaction: ${entry.key}',
        );
        expect(redacted, contains('${entry.value}[redacted]'));
      }
    });

    test('scrubs bearer tokens', () {
      const AiFailure failure = AiFailure(
        AiFailureKind.unknown,
        detail: 'header was Authorization: Bearer abc123def456ghi',
      );

      final String redacted = failure.redact();
      expect(redacted.contains('abc123def456ghi'), isFalse);
      expect(redacted, contains('Bearer [redacted]'));
    });

    test('strips base64 image payloads', () {
      final AiFailure failure = AiFailure(
        AiFailureKind.unknown,
        detail: 'body: data:image/jpeg;base64,${'A' * 400}',
      );

      final String redacted = failure.redact();
      expect(redacted, contains('[image omitted]'));
      expect(redacted.length, lessThan(280));
    });

    test('kind name alone when there is no detail', () {
      const AiFailure failure = AiFailure(AiFailureKind.noNetwork);
      expect(failure.redact(), 'noNetwork');
    });
  });

  group('AiFailure.fromDioException', () {
    DioException dio(DioExceptionType type, {Object? error}) => DioException(
          requestOptions: RequestOptions(path: '/chat/completions'),
          type: type,
          error: error,
        );

    test('connectionError maps to noNetwork', () {
      expect(
        AiFailure.fromDioException(dio(DioExceptionType.connectionError)).kind,
        AiFailureKind.noNetwork,
      );
    });

    test('a socket failure maps to noNetwork', () {
      final AiFailure failure = AiFailure.fromDioException(
        dio(
          DioExceptionType.unknown,
          error: const SocketException('Connection refused'),
        ),
      );
      expect(failure.kind, AiFailureKind.noNetwork);
    });

    test('a TLS handshake failure is NOT reported as offline', () {
      // Previously any SocketException became "You're offline", which sends the
      // user to check their wifi when the real fault is the TLS layer.
      final AiFailure failure = AiFailure.fromDioException(
        dio(
          DioExceptionType.unknown,
          error: const HandshakeException('CERTIFICATE_VERIFY_FAILED'),
        ),
      );
      expect(failure.kind, AiFailureKind.serverError);
      expect(failure.kind, isNot(AiFailureKind.noNetwork));
    });

    test('a handshake error wrapped in a SocketException is not offline', () {
      final AiFailure failure = AiFailure.fromDioException(
        dio(
          DioExceptionType.unknown,
          error: const SocketException('TLS handshake failed'),
        ),
      );
      expect(failure.kind, AiFailureKind.serverError);
    });

    test('timeouts map to timeout, not offline', () {
      for (final DioExceptionType type in <DioExceptionType>[
        DioExceptionType.connectionTimeout,
        DioExceptionType.sendTimeout,
        DioExceptionType.receiveTimeout,
      ]) {
        expect(
          AiFailure.fromDioException(dio(type)).kind,
          AiFailureKind.timeout,
        );
      }
    });

    test('cancellation is not retryable', () {
      final AiFailure failure =
          AiFailure.fromDioException(dio(DioExceptionType.cancel));
      expect(failure.kind, AiFailureKind.cancelled);
      expect(failure.canRetry, isFalse);
    });

    test('maps HTTP status codes', () {
      AiFailure forStatus(int status) => AiFailure.fromDioException(
            DioException(
              requestOptions: RequestOptions(path: '/chat/completions'),
              type: DioExceptionType.badResponse,
              response: Response<dynamic>(
                requestOptions: RequestOptions(path: '/chat/completions'),
                statusCode: status,
              ),
            ),
          );

      expect(forStatus(401).kind, AiFailureKind.invalidApiKey);
      expect(forStatus(403).kind, AiFailureKind.invalidApiKey);
      expect(forStatus(404).kind, AiFailureKind.modelUnavailable);
      expect(forStatus(413).kind, AiFailureKind.imageTooLarge);
      expect(forStatus(422).kind, AiFailureKind.schemaViolation);
      expect(forStatus(429).kind, AiFailureKind.rateLimited);
      expect(forStatus(500).kind, AiFailureKind.serverError);
      expect(forStatus(503).kind, AiFailureKind.serverError);
    });
  });

  group('AiFailure copy', () {
    test('provider name appears in user-facing copy', () {
      const AiFailure failure = AiFailure(AiFailureKind.serverError);
      final AiFailure tagged = failure.withProvider('Gemini');

      expect(tagged.title, contains('Gemini'));
      expect(tagged.kind, failure.kind);
    });

    test('untagged failures read neutrally rather than naming null', () {
      const AiFailure failure = AiFailure(AiFailureKind.serverError);
      expect(failure.title, isNot(contains('null')));
      expect(failure.message, isNot(contains('null')));
    });

    test('every kind has non-empty copy and both actions', () {
      for (final AiFailureKind kind in AiFailureKind.values) {
        final AiFailure failure = AiFailure(kind);
        expect(failure.title, isNotEmpty, reason: '$kind title');
        expect(failure.message, isNotEmpty, reason: '$kind message');
        expect(failure.primaryAction, isNotEmpty, reason: '$kind primary');
        expect(failure.secondaryAction, isNotEmpty, reason: '$kind secondary');
      }
    });
  });

  group('OCR Label Scan Mode prompts', () {
    test('kScanLabelSystemPrompt is configured for label reading', () {
      expect(kScanLabelSystemPrompt, contains('nutrition facts'));
      expect(kScanLabelSystemPrompt, isNot(equals(kScanSystemPrompt)));
    });
  });
}
