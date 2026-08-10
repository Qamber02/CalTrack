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
      };

  String encode() => jsonEncode(toJson());
}
