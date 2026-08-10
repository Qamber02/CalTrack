import 'dart:convert';

/// Immutable nutrition figures for a single food item or a computed total.
///
/// All values are per-portion (not per-100g) and always non-negative.
/// Construction does not validate — [validateNutrition] owns that, so parsing
/// and checking stay separable and independently testable.
class Nutrition {
  const Nutrition({
    required this.calories,
    required this.proteinG,
    required this.carbsG,
    required this.fatG,
    this.fiberG = 0,
  });

  final double calories;
  final double proteinG;
  final double carbsG;
  final double fatG;
  final double fiberG;

  static const Nutrition zero = Nutrition(
    calories: 0,
    proteinG: 0,
    carbsG: 0,
    fatG: 0,
  );

  /// Atwater general factors: 4 kcal/g protein, 4 kcal/g carbohydrate,
  /// 9 kcal/g fat. Fiber is deliberately excluded — it is already counted
  /// within carbohydrate, and double-counting it inflates the estimate.
  double get atwaterCalories => proteinG * 4 + carbsG * 4 + fatG * 9;

  /// Fractional disagreement between stated and macro-derived calories.
  /// Returns 0 when both are zero (an empty item is internally consistent).
  double get atwaterDrift {
    final double derived = atwaterCalories;
    if (derived <= 0 && calories <= 0) return 0;
    if (derived <= 0) return 1;
    return (calories - derived).abs() / derived;
  }

  Nutrition scaled(double factor) => Nutrition(
        calories: calories * factor,
        proteinG: proteinG * factor,
        carbsG: carbsG * factor,
        fatG: fatG * factor,
        fiberG: fiberG * factor,
      );

  Nutrition operator +(Nutrition other) => Nutrition(
        calories: calories + other.calories,
        proteinG: proteinG + other.proteinG,
        carbsG: carbsG + other.carbsG,
        fatG: fatG + other.fatG,
        fiberG: fiberG + other.fiberG,
      );

  Nutrition copyWith({
    double? calories,
    double? proteinG,
    double? carbsG,
    double? fatG,
    double? fiberG,
  }) =>
      Nutrition(
        calories: calories ?? this.calories,
        proteinG: proteinG ?? this.proteinG,
        carbsG: carbsG ?? this.carbsG,
        fatG: fatG ?? this.fatG,
        fiberG: fiberG ?? this.fiberG,
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'calories': calories,
        'protein_g': proteinG,
        'carbs_g': carbsG,
        'fat_g': fatG,
        'fiber_g': fiberG,
      };

  static Nutrition fromJson(Map<String, dynamic> json) => Nutrition(
        calories: _num(json['calories']),
        proteinG: _num(json['protein_g']),
        carbsG: _num(json['carbs_g']),
        fatG: _num(json['fat_g']),
        fiberG: _num(json['fiber_g']),
      );

  /// Coerces untrusted JSON into a finite, non-negative double.
  ///
  /// Model output routinely contains strings ("150 g"), nulls, and occasionally
  /// NaN or negatives — any of which would poison the arithmetic downstream.
  static double _num(Object? v) {
    if (v is num) {
      final double d = v.toDouble();
      return d.isFinite && d >= 0 ? d : 0;
    }
    if (v is String) {
      // Tolerate unit suffixes the model sometimes appends: "150 g", "248kcal".
      final Match? m = RegExp(r'-?\d+(\.\d+)?').firstMatch(v);
      if (m != null) {
        final double? parsed = double.tryParse(m.group(0)!);
        if (parsed != null && parsed.isFinite && parsed >= 0) return parsed;
      }
    }
    return 0;
  }

  @override
  String toString() => jsonEncode(toJson());

  @override
  bool operator ==(Object other) =>
      other is Nutrition &&
      other.calories == calories &&
      other.proteinG == proteinG &&
      other.carbsG == carbsG &&
      other.fatG == fatG &&
      other.fiberG == fiberG;

  @override
  int get hashCode => Object.hash(calories, proteinG, carbsG, fatG, fiberG);
}

/// Which meal an entry belongs to.
enum MealSlot { breakfast, lunch, dinner, snacks }

extension MealSlotX on MealSlot {
  String get label => switch (this) {
        MealSlot.breakfast => 'Breakfast',
        MealSlot.lunch => 'Lunch',
        MealSlot.dinner => 'Dinner',
        MealSlot.snacks => 'Snacks',
      };

  static MealSlot fromName(String name) => MealSlot.values.firstWhere(
        (s) => s.name == name,
        orElse: () => MealSlot.snacks,
      );

  /// Sensible default slot given the time of day, so the scanner pre-selects
  /// the right meal instead of asking every time.
  static MealSlot forHour(int hour) {
    if (hour < 11) return MealSlot.breakfast;
    if (hour < 16) return MealSlot.lunch;
    if (hour < 22) return MealSlot.dinner;
    return MealSlot.snacks;
  }
}
