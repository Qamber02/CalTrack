import 'dart:convert';

import 'nutrition.dart';

/// How much the model claims to trust its own reading of the image.
enum ScanStatus {
  /// Confident enough to present numbers directly.
  ok,

  /// Identified something, but portion or ingredients are uncertain.
  /// UI must require explicit confirmation before diary insertion.
  lowConfidence,

  /// Cannot honestly identify the food. No numbers are shown.
  unidentifiable,
}

extension ScanStatusX on ScanStatus {
  static ScanStatus parse(String? raw) => switch (raw?.trim().toLowerCase()) {
        'ok' => ScanStatus.ok,
        'low_confidence' || 'lowconfidence' => ScanStatus.lowConfidence,
        'unidentifiable' => ScanStatus.unidentifiable,
        // An unrecognised status is treated as uncertain, never as ok.
        _ => ScanStatus.lowConfidence,
      };

  String get wire => switch (this) {
        ScanStatus.ok => 'ok',
        ScanStatus.lowConfidence => 'low_confidence',
        ScanStatus.unidentifiable => 'unidentifiable',
      };
}

/// A note explaining a correction the validator made to model output.
/// Surfaced in the UI so adjustments are visible rather than silent.
class ValidationNote {
  const ValidationNote(this.foodName, this.reason);

  final String foodName;
  final String reason;

  @override
  String toString() => '$foodName: $reason';
}

/// Coerces an untrusted JSON value into a finite, non-negative double.
///
/// Model output routinely contains strings ("150g"), nulls, and occasionally
/// NaN/Infinity, any of which would otherwise poison the arithmetic downstream.
double coerceNonNegative(Object? value) {
  if (value is num) {
    final double d = value.toDouble();
    return d.isFinite && d >= 0 ? d : 0;
  }
  if (value is String) {
    // Tolerate unit suffixes the model sometimes appends: "150 g", "248kcal".
    final Match? m = RegExp(r'-?\d+(\.\d+)?').firstMatch(value);
    if (m != null) {
      final double? parsed = double.tryParse(m.group(0)!);
      if (parsed != null && parsed.isFinite && parsed >= 0) return parsed;
    }
  }
  return 0;
}

/// One food item detected in a photo.
class DetectedFood {
  const DetectedFood({
    required this.name,
    required this.estimatedGrams,
    required this.nutrition,
    required this.confidence,
    this.servingDescription,
    this.wasAdjusted = false,
  });

  final String name;
  final double estimatedGrams;
  final Nutrition nutrition;

  /// 0..1, clamped at parse time.
  final double confidence;

  /// Human-readable portion, e.g. "1 medium breast" — helps users sanity-check
  /// a gram figure they cannot eyeball.
  final String? servingDescription;

  /// True when the validator rewrote these numbers.
  final bool wasAdjusted;

  DetectedFood copyWith({
    String? name,
    double? estimatedGrams,
    Nutrition? nutrition,
    double? confidence,
    String? servingDescription,
    bool? wasAdjusted,
  }) =>
      DetectedFood(
        name: name ?? this.name,
        estimatedGrams: estimatedGrams ?? this.estimatedGrams,
        nutrition: nutrition ?? this.nutrition,
        confidence: confidence ?? this.confidence,
        servingDescription: servingDescription ?? this.servingDescription,
        wasAdjusted: wasAdjusted ?? this.wasAdjusted,
      );

  /// Rescale to a new portion weight, holding nutrient density constant.
  /// This is what runs when the user drags a portion slider.
  DetectedFood withGrams(double grams) {
    final double target = grams.isFinite && grams > 0 ? grams : 0;
    if (estimatedGrams <= 0) {
      return copyWith(estimatedGrams: target);
    }
    final double factor = target / estimatedGrams;
    return copyWith(
      estimatedGrams: target,
      nutrition: nutrition.scaled(factor),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'name': name,
        'estimated_grams': estimatedGrams,
        'calories': nutrition.calories,
        'protein_g': nutrition.proteinG,
        'carbs_g': nutrition.carbsG,
        'fat_g': nutrition.fatG,
        'fiber_g': nutrition.fiberG,
        'confidence': confidence,
        if (servingDescription != null) 'serving': servingDescription,
        'was_adjusted': wasAdjusted,
      };

  static DetectedFood fromJson(Map<String, dynamic> json) {
    final Object? rawName = json['name'];
    final String name = rawName is String && rawName.trim().isNotEmpty
        ? rawName.trim()
        : 'Unknown item';
    final Object? rawServing = json['serving'];
    final String? serving = rawServing is String && rawServing.trim().isNotEmpty
        ? rawServing.trim()
        : null;

    return DetectedFood(
      name: name,
      estimatedGrams: coerceNonNegative(json['estimated_grams']),
      nutrition: Nutrition.fromJson(json),
      confidence: coerceNonNegative(json['confidence']).clamp(0.0, 1.0),
      servingDescription: serving,
      wasAdjusted: json['was_adjusted'] == true,
    );
  }
}

/// Token counts a provider reported for one request.
///
/// Every field is nullable rather than zero-defaulted. A provider that omits
/// `usage` has told us nothing, and recording zero would make an unmeasured scan
/// indistinguishable from a free one once the column is summed — the running
/// total would read as authoritative while quietly understating real spend.
class TokenUsage {
  const TokenUsage({this.promptTokens, this.completionTokens});

  static const TokenUsage unknown = TokenUsage();

  final int? promptTokens;
  final int? completionTokens;

  /// True when the provider reported nothing usable.
  bool get isUnknown => promptTokens == null && completionTokens == null;

  /// Null when nothing was reported; a partial report counts what is there.
  int? get totalTokens =>
      isUnknown ? null : (promptTokens ?? 0) + (completionTokens ?? 0);

  /// Sums two reports, treating an absent count as absent rather than as zero.
  ///
  /// A scan that needed a JSON repair retry made two billable requests. The user
  /// paid for both, so both are recorded; keeping only the second would
  /// under-report every repaired scan by roughly the cost of an image upload,
  /// which is the expensive half.
  TokenUsage operator +(TokenUsage other) => TokenUsage(
        promptTokens: _addReported(promptTokens, other.promptTokens),
        completionTokens:
            _addReported(completionTokens, other.completionTokens),
      );

  static int? _addReported(int? a, int? b) {
    if (a == null) return b;
    if (b == null) return a;
    return a + b;
  }

  /// Reads the `usage` block from an OpenAI-compatible response body.
  ///
  /// All three providers return it beside `choices`, but none is contractually
  /// obliged to and the values are untrusted JSON, so anything unparseable
  /// yields [unknown] rather than a fabricated count.
  static TokenUsage fromResponseBody(Object? data) {
    if (data is! Map) return unknown;
    final Object? usage = data['usage'];
    if (usage is! Map) return unknown;
    return TokenUsage(
      promptTokens: coerceTokenCount(usage['prompt_tokens']),
      completionTokens: coerceTokenCount(usage['completion_tokens']),
    );
  }

  /// A non-negative whole number, or null.
  ///
  /// Rejects fractional values instead of rounding them: a token count is an
  /// integer by definition, so a fractional one means the response shape is not
  /// what we think it is, and guessing would launder that into a real total.
  static int? coerceTokenCount(Object? value) {
    if (value is int) return value >= 0 ? value : null;
    if (value is num) {
      final double d = value.toDouble();
      if (!d.isFinite || d < 0 || d != d.roundToDouble()) return null;
      return d.toInt();
    }
    if (value is String) {
      final int? parsed = int.tryParse(value.trim());
      return parsed != null && parsed >= 0 ? parsed : null;
    }
    return null;
  }
}

/// A complete, validated analysis of one photo.
class ScanResult {
  const ScanResult({
    required this.status,
    required this.foods,
    required this.total,
    required this.notes,
    required this.validationNotes,
    this.clarifyingQuestion,
    this.modelId,
    this.latencyMs,
    this.providerId,
    this.providerName,
    this.usage = TokenUsage.unknown,
    this.isFallback = false,
    this.fallbackReason,
  });

  final ScanStatus status;
  final List<DetectedFood> foods;

  /// Always recomputed on-device by summing [foods]. The model's own total
  /// block is discarded — it is frequently inconsistent with its own items.
  final Nutrition total;

  /// The model's free-text caveat, e.g. "Estimated from visible portion size."
  final String notes;

  /// Corrections the validator applied, shown to the user for transparency.
  final List<ValidationNote> validationNotes;

  /// Populated when [status] is unidentifiable — what to ask the user.
  final String? clarifyingQuestion;

  final String? modelId;
  final int? latencyMs;

  /// Which provider actually produced this result. With a fallback chain the
  /// answering provider may not be the preferred one, and silently substituting
  /// the source of a health number is the same dishonesty the validator exists
  /// to prevent — so the UI shows it.
  final String? providerId;

  /// Display name for [providerId], e.g. "Groq".
  final String? providerName;

  /// Tokens this scan consumed, summed across the initial request and any JSON
  /// repair retry. [TokenUsage.unknown] when the provider reported nothing.
  final TokenUsage usage;

  /// True when the preferred provider failed and a secondary provider answered.
  final bool isFallback;

  /// Human-readable explanation of why a fallback occurred.
  final String? fallbackReason;

  /// Below this, portion estimates are not trustworthy enough to auto-accept.
  static const double kLowConfidenceThreshold = 0.45;

  static const ScanResult empty = ScanResult(
    status: ScanStatus.unidentifiable,
    foods: <DetectedFood>[],
    total: Nutrition.zero,
    notes: '',
    validationNotes: <ValidationNote>[],
  );

  bool get isEmpty => foods.isEmpty;

  /// Mean confidence across detected items; 0 when nothing was detected.
  double get meanConfidence {
    if (foods.isEmpty) return 0;
    final double sum = foods.fold<double>(0, (acc, f) => acc + f.confidence);
    return sum / foods.length;
  }

  /// True when the user must explicitly confirm before this reaches the diary.
  bool get needsReview =>
      status != ScanStatus.ok || meanConfidence < kLowConfidenceThreshold;

  ScanResult copyWith({
    ScanStatus? status,
    List<DetectedFood>? foods,
    Nutrition? total,
    String? notes,
    List<ValidationNote>? validationNotes,
    String? clarifyingQuestion,
    String? modelId,
    int? latencyMs,
    String? providerId,
    String? providerName,
    TokenUsage? usage,
    bool? isFallback,
    String? fallbackReason,
  }) =>
      ScanResult(
        status: status ?? this.status,
        foods: foods ?? this.foods,
        total: total ?? this.total,
        notes: notes ?? this.notes,
        validationNotes: validationNotes ?? this.validationNotes,
        clarifyingQuestion: clarifyingQuestion ?? this.clarifyingQuestion,
        modelId: modelId ?? this.modelId,
        latencyMs: latencyMs ?? this.latencyMs,
        providerId: providerId ?? this.providerId,
        providerName: providerName ?? this.providerName,
        usage: usage ?? this.usage,
        isFallback: isFallback ?? this.isFallback,
        fallbackReason: fallbackReason ?? this.fallbackReason,
      );

  /// Recompute the total from the current food list. Called after every edit.
  ScanResult recomputed() {
    final Nutrition sum = foods.fold<Nutrition>(
      Nutrition.zero,
      (acc, f) => acc + f.nutrition,
    );
    return copyWith(total: sum);
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'status': status.wire,
        'foods': foods.map((f) => f.toJson()).toList(),
        'total': total.toJson(),
        'notes': notes,
        if (clarifyingQuestion != null)
          'clarifying_question': clarifyingQuestion,
        if (modelId != null) 'model_id': modelId,
        if (latencyMs != null) 'latency_ms': latencyMs,
        if (providerId != null) 'provider_id': providerId,
        if (providerName != null) 'provider_name': providerName,
        if (usage.promptTokens != null) 'prompt_tokens': usage.promptTokens,
        if (usage.completionTokens != null)
          'completion_tokens': usage.completionTokens,
        'is_fallback': isFallback,
        if (fallbackReason != null) 'fallback_reason': fallbackReason,
      };

  String encode() => jsonEncode(toJson());

  /// Rebuilds a result from [toJson] output.
  ///
  /// Deliberately does **not** restore [validationNotes]: [toJson] never wrote
  /// them, so there is nothing to restore. A caller replaying a stored result
  /// must re-run [NutritionValidator] rather than present these numbers as
  /// validated — see `NutritionValidator.validate`, which regenerates the
  /// disclosures and re-applies whatever the current thresholds are, instead of
  /// grandfathering old values past newer rules.
  ///
  /// [total] is recomputed from [foods] rather than read, matching the live path
  /// where the model's own total block is discarded. A stored total that
  /// disagreed with its own items — from a hand-edited row or a serialisation
  /// change — cannot survive the round trip.
  static ScanResult fromJson(Map<String, dynamic> json) {
    final Object? rawFoods = json['foods'];
    final List<DetectedFood> foods = rawFoods is List
        ? rawFoods
            .whereType<Map<String, dynamic>>()
            .map(DetectedFood.fromJson)
            .toList()
        : const <DetectedFood>[];

    final Object? rawQuestion = json['clarifying_question'];
    final Object? rawNotes = json['notes'];

    return ScanResult(
      status: ScanStatusX.parse(json['status'] as String?),
      foods: foods,
      total: foods.fold<Nutrition>(
        Nutrition.zero,
        (Nutrition acc, DetectedFood f) => acc + f.nutrition,
      ),
      notes: rawNotes is String ? rawNotes : '',
      validationNotes: const <ValidationNote>[],
      clarifyingQuestion: rawQuestion is String && rawQuestion.trim().isNotEmpty
          ? rawQuestion.trim()
          : null,
      modelId: json['model_id'] as String?,
      latencyMs: TokenUsage.coerceTokenCount(json['latency_ms']),
      providerId: json['provider_id'] as String?,
      providerName: json['provider_name'] as String?,
      usage: TokenUsage(
        promptTokens: TokenUsage.coerceTokenCount(json['prompt_tokens']),
        completionTokens: TokenUsage.coerceTokenCount(json['completion_tokens']),
      ),
    );
  }

  /// Decodes [encode] output, or null when the stored text is not a usable
  /// result.
  ///
  /// Returns null rather than throwing: the only caller is the duplicate-scan
  /// lookup, where an undecodable row means "no cache hit, scan normally". A
  /// throw there would turn a stale row into a failed scan.
  static ScanResult? decode(String? source) {
    if (source == null || source.isEmpty) return null;
    try {
      final Object? decoded = jsonDecode(source);
      if (decoded is! Map<String, dynamic>) return null;
      return fromJson(decoded);
    } on FormatException {
      return null;
    }
  }
}
