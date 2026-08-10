import 'dart:math' as math;

import '../data/models/nutrition.dart';
import '../data/models/profile.dart';

/// Target nutrition calculations based on Mifflin-St Jeor formula.
///
/// BMR (kcal/day):
/// - Male: 10 * weight(kg) + 6.25 * height(cm) - 5 * age(y) + 5
/// - Female: 10 * weight(kg) + 6.25 * height(cm) - 5 * age(y) - 161
///
/// TDEE = BMR * activityMultiplier (1.2 to 1.9)
/// Target calories = TDEE * goalFactor (-20% / 0% / +15%)
/// Floored at 1200 kcal for female, 1500 kcal for male.
///
/// Macros:
/// - Protein: 2.0 g/kg (within 1.6-2.2 g/kg range)
/// - Fat: 25% of target calories (9 kcal/g)
/// - Carbs: Remainder of target calories after protein and fat (4 kcal/g)
abstract final class TargetCalculator {
  /// Base Metabolic Rate (BMR) in kcal.
  static double calculateBmr({
    required BiologicalSex sex,
    required double weightKg,
    required double heightCm,
    required int age,
  }) {
    final double base = 10 * weightKg + 6.25 * heightCm - 5 * age;
    return sex == BiologicalSex.male ? base + 5 : base - 161;
  }

  /// Total Daily Energy Expenditure (TDEE) in kcal.
  static double calculateTdee(Profile profile) {
    final double bmr = calculateBmr(
      sex: profile.sex,
      weightKg: profile.weightKg,
      heightCm: profile.heightCm,
      age: profile.age,
    );
    return bmr * profile.activityLevel.multiplier;
  }

  /// Target daily calories with goal adjustment and safety floor.
  static double calculateTargetCalories(Profile profile) {
    final double tdee = calculateTdee(profile);
    final double adjusted = tdee * profile.goal.factor;

    // Floored at 1200 kcal (female) / 1500 kcal (male).
    final double floor = profile.sex == BiologicalSex.male ? 1500.0 : 1200.0;
    return math.max(adjusted, floor);
  }

  /// Full target nutrition breakdown for a user profile.
  static Nutrition calculateTargetNutrition(Profile profile) {
    final double calories = calculateTargetCalories(profile);

    // Protein: 2.0 g/kg of body weight
    final double proteinG = profile.weightKg * 2.0;
    final double proteinKcal = proteinG * 4;

    // Fat: 25% of total calories
    final double fatKcal = calories * 0.25;
    final double fatG = fatKcal / 9;

    // Carbs: Remainder
    final double carbsKcal = math.max(0.0, calories - proteinKcal - fatKcal);
    final double carbsG = carbsKcal / 4;

    // Fiber: ~14g per 1000 kcal
    final double fiberG = (calories / 1000) * 14;

    return Nutrition(
      calories: calories.roundToDouble(),
      proteinG: proteinG.roundToDouble(),
      carbsG: carbsG.roundToDouble(),
      fatG: fatG.roundToDouble(),
      fiberG: fiberG.roundToDouble(),
    );
  }
}
