/// Provider-specific configuration for the AI backends the app can talk to.
///
/// All three supported providers speak the OpenAI chat-completions wire format,
/// so there is one client ([AiClient]) parameterised by one of these configs
/// rather than three hand-written clients. What genuinely differs between them
/// is the base URL, the auth/attribution headers, and — the subtle one — how
/// their model listings signal that a model accepts images.
library;

/// The AI backends this app supports.
enum AiProvider { groq, gemini, openRouter }

/// How a provider's `/models` listing indicates image capability.
///
/// This is the one place where the providers genuinely diverge, and getting it
/// wrong means offering the user a text-only model for food photos.
enum VisionSignal {
  /// Groq: a chat model reporting `max_file_size` is the practical signal that
  /// it accepts images.
  maxFileSize,

  /// OpenRouter: `architecture.input_modalities` contains `image`.
  inputModalities,

  /// Gemini's OpenAI-compatibility listing returns minimal metadata, so fall
  /// back to matching known-multimodal model families by name.
  nameAllowlist,
}

extension AiProviderX on AiProvider {
  /// Stable identifier used in storage keys and persisted scan rows.
  /// Deliberately not `name` so a future enum rename cannot silently orphan
  /// stored keys.
  String get id => switch (this) {
        AiProvider.groq => 'groq',
        AiProvider.gemini => 'gemini',
        AiProvider.openRouter => 'openrouter',
      };

  String get displayName => switch (this) {
        AiProvider.groq => 'Groq',
        AiProvider.gemini => 'Gemini',
        AiProvider.openRouter => 'OpenRouter',
      };

  static AiProvider? fromId(String? id) => switch (id) {
        'groq' => AiProvider.groq,
        'gemini' => AiProvider.gemini,
        'openrouter' => AiProvider.openRouter,
        _ => null,
      };

  AiProviderConfig get config => switch (this) {
        AiProvider.groq => AiProviderConfig.groq,
        AiProvider.gemini => AiProviderConfig.gemini,
        AiProvider.openRouter => AiProviderConfig.openRouter,
      };
}

/// Immutable wire configuration for one provider.
class AiProviderConfig {
  const AiProviderConfig({
    required this.provider,
    required this.baseUrl,
    required this.visionSignal,
    required this.defaultVisionModel,
    required this.defaultChatModel,
    required this.keyHint,
    required this.consoleUrl,
    this.extraHeaders = const <String, String>{},
    this.visionModelNameMarkers = const <String>[],
    this.supportsJsonResponseFormat = true,
  });

  final AiProvider provider;

  /// OpenAI-compatible base, including any version path segment. Endpoints are
  /// appended as `/models` and `/chat/completions`.
  final String baseUrl;

  final VisionSignal visionSignal;

  /// Used until the live `/models` probe supplies a better candidate.
  final String defaultVisionModel;
  final String defaultChatModel;

  /// Shown in the key entry field, e.g. "Paste gsk_... key".
  final String keyHint;

  /// Where the user goes to obtain a key.
  final String consoleUrl;

  /// Sent alongside `Authorization` on every request. OpenRouter uses these for
  /// attribution; the others send nothing extra.
  final Map<String, String> extraHeaders;

  /// Substrings marking an image-capable model, for [VisionSignal.nameAllowlist].
  final List<String> visionModelNameMarkers;

  /// Whether `response_format: {type: json_object}` is accepted. Sending it to a
  /// provider that rejects it turns every scan into a 400.
  final bool supportsJsonResponseFormat;

  String get id => provider.id;
  String get displayName => provider.displayName;

  static const AiProviderConfig groq = AiProviderConfig(
    provider: AiProvider.groq,
    baseUrl: 'https://api.groq.com/openai/v1',
    visionSignal: VisionSignal.maxFileSize,
    defaultVisionModel: 'meta-llama/llama-4-scout-17b-16e-instruct',
    defaultChatModel: 'openai/gpt-oss-120b',
    keyHint: 'Paste gsk_... key',
    consoleUrl: 'https://console.groq.com/keys',
  );

  /// Gemini exposes an OpenAI-compatibility layer, which keeps the request and
  /// response shapes identical to the other two. The native
  /// `:generateContent` API would need a separate message format
  /// (`contents`/`parts`/`inline_data`) for no functional gain here.
  static const AiProviderConfig gemini = AiProviderConfig(
    provider: AiProvider.gemini,
    baseUrl: 'https://generativelanguage.googleapis.com/v1beta/openai',
    visionSignal: VisionSignal.nameAllowlist,
    defaultVisionModel: 'gemini-2.5-flash',
    defaultChatModel: 'gemini-2.5-flash',
    keyHint: 'Paste AIza... key',
    consoleUrl: 'https://aistudio.google.com/apikey',
    // Every current Gemini chat model is multimodal; these markers keep the
    // filter from offering embedding or TTS-only models for a food photo.
    visionModelNameMarkers: <String>['gemini'],
  );

  static const AiProviderConfig openRouter = AiProviderConfig(
    provider: AiProvider.openRouter,
    baseUrl: 'https://openrouter.ai/api/v1',
    visionSignal: VisionSignal.inputModalities,
    defaultVisionModel: 'google/gemini-2.5-flash',
    defaultChatModel: 'google/gemini-2.5-flash',
    keyHint: 'Paste sk-or-v1-... key',
    consoleUrl: 'https://openrouter.ai/keys',
    // Optional attribution headers. Harmless if the endpoint ignores them.
    extraHeaders: <String, String>{
      'HTTP-Referer': 'https://github.com/caltracker',
      'X-Title': 'CalTrack',
    },
  );

  static const List<AiProviderConfig> all = <AiProviderConfig>[
    groq,
    gemini,
    openRouter,
  ];
}

/// One model as reported by a provider's `/models` endpoint.
class AiModelInfo {
  const AiModelInfo({
    required this.id,
    required this.isVision,
    required this.active,
  });

  final String id;
  final bool isVision;
  final bool active;

  /// Parses a listing entry using the given provider's capability convention.
  ///
  /// The previous Groq-only heuristic also matched `id.contains('qwen')`, which
  /// misclassifies badly on OpenRouter — it lists many text-only `qwen/*`
  /// models. Capability is now read from each provider's actual field.
  factory AiModelInfo.fromJson(
    Map<String, dynamic> json,
    AiProviderConfig config,
  ) {
    final String id = json['id'] as String? ?? '';
    // Groq reports `active`; the others omit it, where presence in the listing
    // implies availability.
    final bool active = json['active'] as bool? ?? true;

    final bool isVision = switch (config.visionSignal) {
      VisionSignal.maxFileSize =>
        json['max_file_size'] != null || id.contains('vision'),
      VisionSignal.inputModalities => _hasImageModality(json),
      VisionSignal.nameAllowlist => _matchesMarker(id, config),
    };

    return AiModelInfo(id: id, isVision: isVision, active: active);
  }

  static bool _hasImageModality(Map<String, dynamic> json) {
    final Object? architecture = json['architecture'];
    if (architecture is! Map<String, dynamic>) return false;
    final Object? modalities = architecture['input_modalities'];
    if (modalities is List) {
      return modalities.any((Object? m) => m == 'image');
    }
    // Older shape: a single `modality` string like "text+image->text".
    final Object? modality = architecture['modality'];
    return modality is String && modality.contains('image');
  }

  static bool _matchesMarker(String id, AiProviderConfig config) {
    final String lower = id.toLowerCase();
    // Exclude families that cannot take an image even when the family name
    // otherwise matches.
    const List<String> excluded = <String>[
      'embedding',
      'embed',
      'aqa',
      'tts',
      'imagen',
      'veo',
    ];
    if (excluded.any(lower.contains)) return false;
    return config.visionModelNameMarkers.any(lower.contains);
  }
}
