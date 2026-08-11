import 'dart:math' as math;

import '../data/models/nutrition.dart';
import '../data/models/scan_result.dart';

/// Validates AI nutrition output against physical law before it reaches the UI.
///
/// Without this layer the app is a random number generator with a nice font.
/// Every AI response passes through here; nothing is displayed or persisted
/// without clearing these checks:
///
/// 1. Sanity ranges  — finite, non-negative, bounded per item.
/// 2. Caloric density — kcal/g <= 9.5. Pure fat is 9.0; higher is impossible.
/// 3. Atwater         — kcal ~= 4*protein + 4*carbs + 9*fat, within 25%.
/// 4. Mass conservation — protein + carbs + fat <= grams * 1.05.
/// 5. Totals          — recomputed on-device; the model's own total is dropped.
///
/// Order matters. Ranges run first so later maths never sees NaN. Density runs
/// before Atwater because an absurd calorie figure would otherwise be treated
/// as the trusted side of the comparison.
class NutritionValidator {
  const NutritionValidator();

  /// Atwater drift beyond this fraction triggers recomputation from macros.
  static const double kMaxAtwaterDrift = 0.25;

  /// Pure fat is 9.0 kcal/g. A small margin allows for rounding in the source
  /// data; anything above this is not a real food.
  static const double kMaxCaloricDensity = 9.5;

  /// Macros may exceed stated mass slightly (rounding, moisture assumptions),
  /// but not meaningfully — mass cannot be created.
  static const double kMassTolerance = 1.05;

  /// Per-item ceilings. A single plated item above these is a model error,
  /// not a meal.
  static const double kMaxCaloriesPerItem = 5000;
  static const double kMaxGramsPerItem = 3000;

  /// Fiber is a carbohydrate and is already included in the carbs figure, so
  /// it is excluded from the macro mass sum to avoid double-counting.
  static double macroMassG(Nutrition n) => n.proteinG + n.carbsG + n.fatG;

  /// Applies every check to a single detected food, appending a note for each
  /// correction so the UI can show what was changed and why.
  DetectedFood validateFood(DetectedFood food, List<ValidationNote> notes) {
    bool adjusted = food.wasAdjusted;

    // 1. Ranges — run first so nothing downstream divides by NaN.
    Nutrition n = _clampNutrition(food.nutrition);
    double grams = food.estimatedGrams;

    if (!grams.isFinite || grams < 0 || grams > kMaxGramsPerItem) {
      notes.add(
        ValidationNote(
          food.name,
          'Portion was out of range, reset to 100 g',
        ),
      );
      grams = 100;
      adjusted = true;
    }

    // 2. Caloric density.
    if (grams > 0) {
      final double density = n.calories / grams;
      if (density > kMaxCaloricDensity) {
        notes.add(
          ValidationNote(
            food.name,
            'Density was ${density.toStringAsFixed(1)} kcal/g, above the 9.5 '
            'maximum; calories recomputed from macros',
          ),
        );
        n = n.copyWith(calories: n.atwaterCalories);
        adjusted = true;
      }
    }

    // 3. Atwater consistency.
    final double drift = n.atwaterDrift;
    if (drift > kMaxAtwaterDrift) {
      notes.add(
        ValidationNote(
          food.name,
          'Calories were ${(drift * 100).toStringAsFixed(0)}% away from the macro '
          'total; recomputed',
        ),
      );
      n = n.copyWith(calories: n.atwaterCalories);
      adjusted = true;
    }

    // 4. Mass conservation.
    if (grams > 0) {
      final double macroSum = macroMassG(n);
      final double ceiling = grams * kMassTolerance;
      if (macroSum > ceiling && macroSum > 0) {
        final double factor = ceiling / macroSum;
        notes.add(
          ValidationNote(
            food.name,
            'Macros weighed more than the portion; scaled to '
            '${(factor * 100).toStringAsFixed(0)}%',
          ),
        );
        n = Nutrition(
          calories: n.calories * factor,
          proteinG: n.proteinG * factor,
          carbsG: n.carbsG * factor,
          fatG: n.fatG * factor,
          fiberG: n.fiberG * factor,
        );
        adjusted = true;
      }
    }

    // Fiber cannot exceed carbs — it is a subset of them.
    if (n.fiberG > n.carbsG) {
      n = n.copyWith(fiberG: n.carbsG);
      adjusted = true;
    }

    return food.copyWith(
      estimatedGrams: grams,
      nutrition: n,
      confidence: food.confidence.clamp(0.0, 1.0),
      wasAdjusted: adjusted,
    );
  }

  /// Validates a whole scan and recomputes its total from the cleaned items.
  ///
  /// The model's own `total` block is intentionally discarded: it is frequently
  /// inconsistent with the items it accompanies, and a total that disagrees
  /// with its own breakdown is worse than no total at all.
  ScanResult validate(ScanResult result) {
    final List<ValidationNote> notes = <ValidationNote>[];

    // Drop items that carry no information at all — a zero-gram, zero-calorie
    // entry is noise the user would have to delete by hand.
    final List<DetectedFood> cleaned = result.foods
        .map((f) => validateFood(f, notes))
        .where((f) => f.estimatedGrams > 0 || f.nutrition.calories > 0)
        .toList(growable: false);

    final Nutrition total = cleaned.fold<Nutrition>(
      Nutrition.zero,
      (acc, f) => acc + f.nutrition,
    );

    // If validation emptied the list, the scan found nothing usable.
    final ScanStatus status =
        cleaned.isEmpty ? ScanStatus.unidentifiable : result.status;

    return result.copyWith(
      status: status,
      foods: cleaned,
      total: total,
      validationNotes: notes,
    );
  }

  Nutrition _clampNutrition(Nutrition n) => Nutrition(
        calories: _bounded(n.calories, kMaxCaloriesPerItem),
        proteinG: _bounded(n.proteinG, 500),
        carbsG: _bounded(n.carbsG, 1000),
        fatG: _bounded(n.fatG, 500),
        fiberG: _bounded(n.fiberG, 200),
      );

  double _bounded(double v, double max) {
    if (!v.isFinite || v < 0) return 0;
    return math.min(v, max);
  }
}

/// Decodes a stored scan result and puts it back through validation.
///
/// The single entry point for replaying a persisted result, so no caller can
/// accidentally present stored numbers as validated ones. Returns null when the
/// text is undecodable or when validation leaves nothing usable — both mean
/// "no result to reuse", which the duplicate-scan flow treats as a cache miss.
///
/// Re-validating is not redundant with the validation the result already passed:
///
///  * [ScanResult.toJson] never serialised [ScanResult.validationNotes], so a
///    decoded result arrives with the validator's disclosures stripped.
///    Replaying it verbatim would show corrected figures as if the model had
///    produced them — the opposite of what those notes exist for.
///  * The thresholds in [NutritionValidator] will tighten over time. A stored
///    result must clear the *current* rules, not the ones in force when it was
///    written.
///  * The row is a plain SQLite file on the device. Treating it as trusted input
///    because it originated locally would be a strictly weaker check than the
///    one applied to the provider response it came from.
///
/// Validation is pure arithmetic over a handful of items, so there is no cost
/// argument for skipping it.
ScanResult? revalidateStoredResult(String? resultJson) {
  final ScanResult? decoded = ScanResult.decode(resultJson);
  if (decoded == null) return null;

  final ScanResult revalidated = const NutritionValidator().validate(decoded);
  return revalidated.isEmpty ? null : revalidated;
}
