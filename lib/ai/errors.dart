import 'dart:io';

import 'package:dio/dio.dart';

/// Every way the scan or chat pipeline can fail, as a closed set.
///
/// The spec asks for useful recovery actions instead of "Something went wrong",
/// so each kind carries a headline, an explanation and a concrete next step.
/// UI never invents its own copy for failures — it renders these.
enum AiFailureKind {
  // ── Input problems (caught before any network call) ──
  imageUnreadable,
  imageTooLarge,
  unsupportedFormat,
  imageEmpty,
  imageTooBlurry,

  // ── Transport ──
  noNetwork,
  timeout,
  cancelled,

  // ── Provider ──
  missingApiKey,
  invalidApiKey,
  rateLimited,
  modelUnavailable,
  serverError,

  // ── Response ──
  malformedResponse,
  schemaViolation,
  unidentifiableFood,

  unknown,
}

/// A failure with user-facing recovery guidance attached.
class AiFailure implements Exception {
  const AiFailure(
    this.kind, {
    this.detail,
    this.retryAfter,
    this.canRetry = true,
    this.providerName,
  });

  final AiFailureKind kind;

  /// Internal detail for diagnostics. Never contains image bytes, prompt text
  /// or key material — see [redact].
  final String? detail;

  /// Populated for [AiFailureKind.rateLimited] from the `Retry-After` header.
  final Duration? retryAfter;

  final bool canRetry;

  /// Display name of the provider that produced this failure, e.g. "Groq".
  /// Null when the failure is provider-independent (input problems, transport).
  final String? providerName;

  /// Provider name for user-facing copy, falling back to a neutral noun so the
  /// strings never read as "null is having trouble".
  String get _provider => providerName ?? 'The AI provider';

  /// Returns a copy tagged with the provider that produced it. Used by the
  /// router so multi-provider failures name the responsible service.
  AiFailure withProvider(String name) => AiFailure(
        kind,
        detail: detail,
        retryAfter: retryAfter,
        canRetry: canRetry,
        providerName: name,
      );

  String get title => switch (kind) {
        AiFailureKind.imageUnreadable => "Couldn't read that image",
        AiFailureKind.imageTooLarge => 'That photo is too large',
        AiFailureKind.unsupportedFormat => 'Unsupported image format',
        AiFailureKind.imageEmpty => 'That image looks empty',
        AiFailureKind.imageTooBlurry => 'The photo is too blurry',
        AiFailureKind.noNetwork => "You're offline",
        AiFailureKind.timeout => 'The analysis took too long',
        AiFailureKind.cancelled => 'Scan cancelled',
        AiFailureKind.missingApiKey => 'No API key set',
        AiFailureKind.invalidApiKey => 'That API key was rejected',
        AiFailureKind.rateLimited => 'Too many scans right now',
        AiFailureKind.modelUnavailable => 'The vision model is unavailable',
        AiFailureKind.serverError => '$_provider is having trouble',
        AiFailureKind.malformedResponse => "The AI's reply was unreadable",
        AiFailureKind.schemaViolation => "The AI's numbers didn't add up",
        AiFailureKind.unidentifiableFood => "I can't identify this reliably",
        AiFailureKind.unknown => 'Something unexpected happened',
      };

  String get message => switch (kind) {
        AiFailureKind.imageUnreadable =>
          'The file may be corrupted or still downloading.',
        AiFailureKind.imageTooLarge =>
          'Photos are compressed before sending, but this one is still over the '
              '20 MB limit.',
        AiFailureKind.unsupportedFormat =>
          'Use a JPEG, PNG, WebP or HEIC photo. Screenshots of videos and '
              'animated GIFs are not supported.',
        AiFailureKind.imageEmpty =>
          "There's no visible food in this photo — it looks like a blank or "
              'very dark frame.',
        AiFailureKind.imageTooBlurry =>
          'Portion sizes need visible detail. Hold steady and let the camera '
              'focus before capturing.',
        AiFailureKind.noNetwork =>
          'Food analysis needs an internet connection. Your diary still works '
              'offline.',
        AiFailureKind.timeout =>
          '$_provider did not respond in time. This usually clears up '
              'immediately.',
        AiFailureKind.cancelled => 'No changes were made.',
        AiFailureKind.missingApiKey =>
          'Add an API key in Settings to enable AI scanning.',
        AiFailureKind.invalidApiKey =>
          'The key may have been revoked or copied incompletely.',
        AiFailureKind.rateLimited =>
          'You have hit the request limit. Waiting a moment will clear it.',
        AiFailureKind.modelUnavailable =>
          'The configured vision model is not currently available on your '
              'account. You can pick a different model in Settings.',
        AiFailureKind.serverError =>
          "This is on $_provider's side, not yours. Trying again usually works.",
        AiFailureKind.malformedResponse =>
          'The model returned something that was not valid analysis data.',
        AiFailureKind.schemaViolation =>
          'The returned nutrition values failed our physical-plausibility '
              'checks, so they were not shown.',
        AiFailureKind.unidentifiableFood =>
          'The food or portion is not clear enough for an honest estimate.',
        AiFailureKind.unknown => 'The scan could not be completed.',
      };

  /// The primary button label on the error state.
  String get primaryAction => switch (kind) {
        AiFailureKind.imageUnreadable ||
        AiFailureKind.unsupportedFormat ||
        AiFailureKind.imageEmpty ||
        AiFailureKind.imageTooBlurry ||
        AiFailureKind.imageTooLarge =>
          'Retake photo',
        AiFailureKind.missingApiKey ||
        AiFailureKind.invalidApiKey ||
        AiFailureKind.modelUnavailable =>
          'Open Settings',
        AiFailureKind.unidentifiableFood => 'Enter manually',
        AiFailureKind.cancelled => 'Close',
        _ => 'Try again',
      };

  /// Always offered, because manual entry is the universal escape hatch.
  String get secondaryAction => switch (kind) {
        AiFailureKind.unidentifiableFood => 'Retake photo',
        AiFailureKind.cancelled => 'Scan again',
        _ => 'Enter manually',
      };

  /// Safe one-line diagnostic. Strips anything that could carry user content.
  ///
  /// Every supported provider's key format is scrubbed here. This is the only
  /// path by which key material could reach a screen or a log, so a new
  /// provider means a new pattern in this list.
  String redact() {
    final String? d = detail;
    if (d == null || d.isEmpty) return kind.name;
    final String scrubbed = d
        // Groq: gsk_...
        .replaceAll(RegExp(r'gsk_[A-Za-z0-9]+'), 'gsk_[redacted]')
        // Google AI Studio / Gemini: AIza...
        .replaceAll(RegExp(r'AIza[0-9A-Za-z_\-]+'), 'AIza[redacted]')
        // OpenRouter: sk-or-v1-...
        .replaceAll(RegExp(r'sk-or-v1-[A-Za-z0-9]+'), 'sk-or-v1-[redacted]')
        // Generic OpenAI-style and any bearer token that slipped through.
        .replaceAll(RegExp(r'sk-[A-Za-z0-9_\-]{16,}'), 'sk-[redacted]')
        .replaceAll(
          RegExp(r'[Bb]earer\s+[A-Za-z0-9._\-]+'),
          'Bearer [redacted]',
        )
        .replaceAll(
          RegExp(r'data:image/[^;]+;base64,[A-Za-z0-9+/=]+'),
          '[image omitted]',
        )
        .replaceAll(RegExp(r'[A-Za-z0-9+/=]{200,}'), '[blob omitted]');
    final String clipped =
        scrubbed.length > 240 ? '${scrubbed.substring(0, 240)}…' : scrubbed;
    return '${kind.name}: $clipped';
  }

  @override
  String toString() => 'AiFailure(${redact()})';

  /// Matches TLS/certificate failures that Android surfaces as a SocketException
  /// or bare exception under [DioExceptionType.unknown]. Without this they are
  /// indistinguishable from a genuine loss of connectivity and get reported as
  /// "You're offline", which sends the user to check their wifi for no reason.
  static final RegExp _tlsMarker = RegExp(
    r'handshake|certificate|tls|ssl|cert_|x509',
    caseSensitive: false,
  );

  /// Maps transport-level exceptions onto the taxonomy.
  ///
  /// Kept in one place so every call site fails identically.
  static AiFailure fromDioException(DioException e) {
    switch (e.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
        return const AiFailure(AiFailureKind.timeout);
      case DioExceptionType.cancel:
        return const AiFailure(AiFailureKind.cancelled, canRetry: false);
      case DioExceptionType.connectionError:
        return const AiFailure(AiFailureKind.noNetwork);
      case DioExceptionType.badCertificate:
        return const AiFailure(
          AiFailureKind.serverError,
          detail: 'bad certificate',
        );
      case DioExceptionType.unknown:
        final Object? cause = e.error;
        if (cause is HandshakeException || cause is TlsException) {
          return AiFailure(
            AiFailureKind.serverError,
            detail: 'TLS failure: ${cause.runtimeType}',
          );
        }
        if (cause is SocketException) {
          // A TLS error can arrive wrapped in a SocketException on some Android
          // stacks. Only call it offline when it genuinely looks like one.
          if (_tlsMarker.hasMatch(cause.toString())) {
            return const AiFailure(
              AiFailureKind.serverError,
              detail: 'TLS failure',
            );
          }
          return const AiFailure(AiFailureKind.noNetwork);
        }
        if (cause != null && _tlsMarker.hasMatch(cause.toString())) {
          return const AiFailure(
            AiFailureKind.serverError,
            detail: 'TLS failure',
          );
        }
        return AiFailure(AiFailureKind.unknown, detail: e.message);
      case DioExceptionType.badResponse:
        return _fromStatus(e.response?.statusCode, e.response);
    }
  }

  static AiFailure _fromStatus(int? status, Response<dynamic>? response) {
    switch (status) {
      case 401:
      case 403:
        return const AiFailure(
          AiFailureKind.invalidApiKey,
          canRetry: false,
        );
      case 404:
        return const AiFailure(
          AiFailureKind.modelUnavailable,
          canRetry: false,
        );
      case 413:
        return const AiFailure(AiFailureKind.imageTooLarge, canRetry: false);
      case 422:
        return const AiFailure(AiFailureKind.schemaViolation);
      case 429:
        return AiFailure(
          AiFailureKind.rateLimited,
          retryAfter: _parseRetryAfter(response),
        );
      default:
        if (status != null && status >= 500) {
          return AiFailure(
            AiFailureKind.serverError,
            detail: 'HTTP $status',
          );
        }
        return AiFailure(AiFailureKind.unknown, detail: 'HTTP $status');
    }
  }

  /// Providers return `retry-after` in seconds, sometimes fractional.
  static Duration? _parseRetryAfter(Response<dynamic>? response) {
    final String? raw = response?.headers.value('retry-after');
    if (raw == null) return null;
    final double? seconds = double.tryParse(raw.trim());
    if (seconds == null || seconds.isNaN || seconds <= 0) return null;
    return Duration(milliseconds: (seconds * 1000).clamp(0, 3600000).round());
  }
}
