import 'dart:async';

import 'package:dio/dio.dart';

import '../data/models/scan_result.dart';
import 'ai_client.dart';
import 'errors.dart';
import 'provider_config.dart';

/// Routes AI work across an ordered chain of providers, falling back when one
/// fails in a way another could plausibly succeed at.
///
/// The interesting decision here is *which* failures advance the chain. Retrying
/// everything wastes the user's time and quota; retrying nothing makes the chain
/// pointless. See [_shouldAdvance].
class AiRouter {
  AiRouter({required this.clients, required this.chain});

  /// One client per configured provider, keyed by [AiProviderX.id].
  final Map<AiProvider, AiClient> clients;

  /// Provider order to attempt. First entry is the user's preferred provider.
  final List<AiProvider> chain;

  /// Failures that mean "this provider cannot do it, but another might".
  static bool _shouldAdvance(AiFailureKind kind) => switch (kind) {
        // Provider-specific problems — a different provider is a real fix.
        AiFailureKind.missingApiKey ||
        AiFailureKind.invalidApiKey ||
        AiFailureKind.modelUnavailable ||
        AiFailureKind.rateLimited ||
        AiFailureKind.serverError ||
        AiFailureKind.malformedResponse =>
          true,

        // User intent — never override it.
        AiFailureKind.cancelled => false,

        // Device-level. Every provider will fail identically, and each attempt
        // costs another connect timeout plus a re-upload of the image.
        AiFailureKind.noNetwork || AiFailureKind.timeout => false,

        // The image itself is the problem; a different provider cannot help.
        AiFailureKind.imageUnreadable ||
        AiFailureKind.imageTooLarge ||
        AiFailureKind.unsupportedFormat ||
        AiFailureKind.imageEmpty ||
        AiFailureKind.imageTooBlurry =>
          false,

        // An honest refusal is a *correct* answer. Re-rolling it across
        // providers until one guesses confidently would invert the whole point
        // of this app — so it stands.
        AiFailureKind.unidentifiableFood => false,

        // The numbers failed plausibility checks. Another model might do
        // better, but the validator already rejected these, so surface it.
        AiFailureKind.schemaViolation => false,

        AiFailureKind.unknown => true,
      };

  /// Providers that currently have a key stored, in chain order.
  Future<List<AiProvider>> configuredChain() async {
    final List<AiProvider> available = <AiProvider>[];
    for (final AiProvider provider in chain) {
      final AiClient? client = clients[provider];
      if (client == null) continue;
      if (await client.isConfigured) available.add(provider);
    }
    return available;
  }

  /// True when at least one provider has a key.
  Future<bool> get hasAnyConfiguredProvider async =>
      (await configuredChain()).isNotEmpty;

  /// Analyses a photo, walking the chain until one provider succeeds.
  ///
  /// [onProviderChange] fires when a fallback occurs, so the UI can say which
  /// provider is actually being used rather than silently substituting one.
  Future<ScanResult> analyzeFoodImage({
    required List<int> jpegBytes,
    CancelToken? cancelToken,
    void Function(String stage)? onStageChange,
    void Function(AiProvider provider, bool isFallback)? onProviderChange,
    bool isLabelMode = false,
  }) async {
    final List<AiProvider> candidates = await configuredChain();

    if (candidates.isEmpty) {
      throw const AiFailure(AiFailureKind.missingApiKey, canRetry: false);
    }

    // Reported when every provider fails: the preferred provider's verdict is
    // the one the user cares about, not whichever happened to be tried last.
    AiFailure? firstFailure;

    for (int i = 0; i < candidates.length; i++) {
      final AiProvider provider = candidates[i];
      final AiClient client = clients[provider]!;

      if (cancelToken?.isCancelled ?? false) {
        throw const AiFailure(AiFailureKind.cancelled, canRetry: false);
      }

      onProviderChange?.call(provider, i > 0);

      try {
        final ScanResult result = await client.analyzeFoodImage(
          jpegBytes: jpegBytes,
          cancelToken: cancelToken,
          onStageChange: onStageChange,
          isLabelMode: isLabelMode,
        );
        if (i > 0 && firstFailure != null) {
          final String primaryName = candidates.first.displayName;
          return result.copyWith(
            isFallback: true,
            fallbackReason:
                'Fell back from $primaryName (${firstFailure.title.toLowerCase()}) to ${provider.displayName}',
          );
        }
        return result;
      } on AiFailure catch (failure) {
        firstFailure ??= failure;

        final bool isLast = i == candidates.length - 1;
        if (isLast || !_shouldAdvance(failure.kind)) {
          throw firstFailure;
        }
        // Otherwise loop to the next provider.
      }
    }

    throw firstFailure ??
        const AiFailure(AiFailureKind.unknown, detail: 'no provider attempted');
  }

  /// Streams a chat reply, falling back across providers on the same rules.
  ///
  /// Fallback happens before the first token is yielded. Once text has been
  /// emitted, switching providers mid-reply would splice two different answers
  /// together, so a mid-stream failure is surfaced rather than retried.
  Stream<String> streamChatResponse({
    required List<Map<String, String>> conversationHistory,
    required String contextBlock,
    CancelToken? cancelToken,
    void Function(AiProvider provider, bool isFallback)? onProviderChange,
  }) async* {
    final List<AiProvider> candidates = await configuredChain();

    if (candidates.isEmpty) {
      throw const AiFailure(AiFailureKind.missingApiKey, canRetry: false);
    }

    AiFailure? firstFailure;

    for (int i = 0; i < candidates.length; i++) {
      final AiProvider provider = candidates[i];
      final AiClient client = clients[provider]!;
      final bool isLast = i == candidates.length - 1;
      bool emitted = false;

      onProviderChange?.call(provider, i > 0);

      try {
        final Stream<String> stream = client.streamChatResponse(
          conversationHistory: conversationHistory,
          contextBlock: contextBlock,
          cancelToken: cancelToken,
        );
        await for (final String chunk in stream) {
          emitted = true;
          yield chunk;
        }
        return;
      } on AiFailure catch (failure) {
        firstFailure ??= failure;
        if (emitted || isLast || !_shouldAdvance(failure.kind)) {
          throw firstFailure;
        }
      }
    }

    throw firstFailure ??
        const AiFailure(AiFailureKind.unknown, detail: 'no provider attempted');
  }

  /// Probes one provider and reports a specific verdict.
  ///
  /// This is what turns a future "it says I'm offline" into a diagnosis: it
  /// distinguishes a blocked socket from DNS, TLS, and auth failures instead of
  /// collapsing them all into one message.
  Future<AiConnectionTestResult> testConnection(AiProvider provider) async {
    final AiClient? client = clients[provider];
    if (client == null) {
      return AiConnectionTestResult(
        provider: provider,
        ok: false,
        summary: 'Provider not configured.',
      );
    }

    try {
      final List<AiModelInfo> models =
          await client.fetchAvailableModels(forceRefresh: true);
      final int visionCount =
          models.where((AiModelInfo m) => m.isVision && m.active).length;
      return AiConnectionTestResult(
        provider: provider,
        ok: true,
        summary: '${models.length} models reachable, '
            '$visionCount image-capable.',
      );
    } on AiFailure catch (failure) {
      return AiConnectionTestResult(
        provider: provider,
        ok: false,
        summary: switch (failure.kind) {
          AiFailureKind.missingApiKey => 'No API key saved for this provider.',
          AiFailureKind.invalidApiKey =>
            'Key rejected (HTTP 401/403). Check it was copied in full.',
          AiFailureKind.noNetwork =>
            'Could not open a connection. If other apps work, the app may be '
                'missing the INTERNET permission, or DNS is failing.',
          AiFailureKind.timeout => 'Connected, but the response timed out.',
          AiFailureKind.serverError =>
            'Reached the provider, but it returned an error or the TLS '
                'handshake failed.',
          AiFailureKind.rateLimited => 'Rate limited. Try again shortly.',
          _ => failure.title,
        },
        failure: failure,
      );
    }
  }
}

/// Outcome of a Settings connection test.
class AiConnectionTestResult {
  const AiConnectionTestResult({
    required this.provider,
    required this.ok,
    required this.summary,
    this.failure,
  });

  final AiProvider provider;
  final bool ok;
  final String summary;
  final AiFailure? failure;
}
