import 'package:caltracker/data/models/nutrition.dart';
import 'package:caltracker/data/models/profile.dart';
import 'package:caltracker/domain/targets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('TargetCalculator', () {
    final DateTime now = DateTime.now();

    test('calculates BMR accurately for male', () {
      final double bmr = TargetCalculator.calculateBmr(
        sex: BiologicalSex.male,
        weightKg: 70,
        heightCm: 175,
        age: 25,
      );
      // 10*70 + 6.25*175 - 5*25 + 5 = 700 + 1093.75 - 125 + 5 = 1673.75
      expect(bmr, closeTo(1673.75, 0.01));
    });

    test('calculates BMR accurately for female', () {
      final double bmr = TargetCalculator.calculateBmr(
        sex: BiologicalSex.female,
        weightKg: 60,
        heightCm: 165,
        age: 30,
      );
      // 10*60 + 6.25*165 - 5*30 - 161 = 600 + 1031.25 - 150 - 161 = 1320.25
      expect(bmr, closeTo(1320.25, 0.01));
    });

    test('enforces calorie safety floor of 1500 for male', () {
      final Profile profile = Profile(
        age: 80,
        sex: BiologicalSex.male,
        heightCm: 150,
        weightKg: 45,
        activityLevel: ActivityLevel.sedentary,
        goal: WeightGoal.lose,
        targetWeightKg: 40,
        createdAt: now,
      );

      final double targetCalories = TargetCalculator.calculateTargetCalories(profile);
      expect(targetCalories, 1500.0);
    });

    test('enforces calorie safety floor of 1200 for female', () {
      final Profile profile = Profile(
        age: 80,
        sex: BiologicalSex.female,
        heightCm: 140,
        weightKg: 40,
        activityLevel: ActivityLevel.sedentary,
        goal: WeightGoal.lose,
        targetWeightKg: 35,
        createdAt: now,
      );

      final double targetCalories = TargetCalculator.calculateTargetCalories(profile);
      expect(targetCalories, 1200.0);
    });

    test('calculates target nutrition macro split', () {
      final Profile profile = Profile(
        age: 30,
        sex: BiologicalSex.male,
        heightCm: 180,
        weightKg: 80,
        activityLevel: ActivityLevel.moderatelyActive,
        goal: WeightGoal.maintain,
        targetWeightKg: 80,
        createdAt: now,
      );

      final Nutrition target = TargetCalculator.calculateTargetNutrition(profile);
      expect(target.calories, greaterThan(2000));
      expect(target.proteinG, 160.0); // 80kg * 2.0g/kg
      expect(target.fatG, greaterThan(0));
      expect(target.carbsG, greaterThan(0));
    });
  });
}
