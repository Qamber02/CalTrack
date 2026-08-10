import 'package:caltracker/ai/validate_nutrition.dart';
import 'package:caltracker/data/models/nutrition.dart';
import 'package:caltracker/data/models/scan_result.dart';
import 'package:flutter_test/flutter_test.dart';

/// The validator is the only thing standing between a hallucinated number and
/// a health decision. These tests encode the physical laws it enforces.
void main() {
  const NutritionValidator validator = NutritionValidator();

  DetectedFood food({
    String name = 'Test food',
    double grams = 100,
    double calories = 100,
    double protein = 10,
    double carbs = 10,
    double fat = 2,
    double fiber = 0,
    double confidence = 0.8,
  }) =>
      DetectedFood(
        name: name,
        estimatedGrams: grams,
        nutrition: Nutrition(
          calories: calories,
          proteinG: protein,
          carbsG: carbs,
          fatG: fat,
          fiberG: fiber,
        ),
        confidence: confidence,
      );

  ScanResult scanOf(List<DetectedFood> foods) => ScanResult(
        status: ScanStatus.ok,
        foods: foods,
        // Deliberately wrong: the validator must discard and recompute this.
        total: const Nutrition(
          calories: 99999,
          proteinG: 99999,
          carbsG: 99999,
          fatG: 99999,
        ),
        notes: '',
        validationNotes: const <ValidationNote>[],
      );

  group('Atwater consistency', () {
    test('accepts calories that match the macro breakdown', () {
      // 46g protein + 0g carbs + 5g fat = 184 + 0 + 45 = 229 kcal.
      final List<ValidationNote> notes = <ValidationNote>[];
      final DetectedFood result = validator.validateFood(
        food(
          name: 'Grilled chicken',
          grams: 150,
          calories: 229,
          protein: 46,
          carbs: 0,
          fat: 5,
        ),
        notes,
      );

      expect(result.nutrition.calories, closeTo(229, 0.01));
      expect(result.wasAdjusted, isFalse);
      expect(notes, isEmpty);
    });

    test('recomputes calories when drift exceeds 25 percent', () {
      // Macros imply 4*20 + 4*20 + 9*10 = 250 kcal, but the model claims 600.
      final List<ValidationNote> notes = <ValidationNote>[];
      final DetectedFood result = validator.validateFood(
        food(grams: 500, calories: 600, protein: 20, carbs: 20, fat: 10),
        notes,
      );

      expect(result.nutrition.calories, closeTo(250, 0.01));
      expect(result.wasAdjusted, isTrue);
      expect(notes.single.reason, contains('macro total'));
    });

    test('tolerates drift just under the threshold', () {
      // Macros imply 250 kcal; 300 is 20 percent off, within tolerance.
      final List<ValidationNote> notes = <ValidationNote>[];
      final DetectedFood result = validator.validateFood(
        food(grams: 500, calories: 300, protein: 20, carbs: 20, fat: 10),
        notes,
      );

      expect(result.nutrition.calories, closeTo(300, 0.01));
      expect(notes, isEmpty);
    });
  });

  group('Caloric density', () {
    test('rejects densities above 9.5 kcal/g as physically impossible', () {
      // 50 g claiming 2000 kcal is 40 kcal/g. Pure fat is 9.
      final List<ValidationNote> notes = <ValidationNote>[];
      final DetectedFood result = validator.validateFood(
        food(grams: 50, calories: 2000, protein: 5, carbs: 5, fat: 20),
        notes,
      );

      // Recomputed from macros: 4*5 + 4*5 + 9*20 = 220 kcal.
      expect(result.nutrition.calories, closeTo(220, 0.01));
      expect(result.wasAdjusted, isTrue);
      expect(notes.first.reason, contains('kcal/g'));
    });

    test('allows pure fat at 9 kcal/g', () {
      // 10 g olive oil, 90 kcal, all fat. Legitimate, sits at the boundary.
      final List<ValidationNote> notes = <ValidationNote>[];
      final DetectedFood result = validator.validateFood(
        food(
          name: 'Olive oil',
          grams: 10,
          calories: 90,
          protein: 0,
          carbs: 0,
          fat: 10,
        ),
        notes,
      );

      expect(result.nutrition.calories, closeTo(90, 0.01));
      expect(notes, isEmpty);
    });
  });

  group('Mass conservation', () {
    test('scales macros that outweigh the stated portion', () {
      // A 100 g portion claiming 80+80+40 = 200 g of macros is impossible.
      final List<ValidationNote> notes = <ValidationNote>[];
      final DetectedFood result = validator.validateFood(
        food(grams: 100, calories: 1000, protein: 80, carbs: 80, fat: 40),
        notes,
      );

      final double macroMass = NutritionValidator.macroMassG(result.nutrition);
      expect(
        macroMass,
        lessThanOrEqualTo(100 * NutritionValidator.kMassTolerance + 0.01),
      );
      expect(result.wasAdjusted, isTrue);
      expect(notes.any((n) => n.reason.contains('weighed more')), isTrue);
    });

    test('leaves a realistic portion untouched', () {
      // 150 g chicken: 46 g protein + 5 g fat = 51 g of macros in 150 g.
      final List<ValidationNote> notes = <ValidationNote>[];
      final DetectedFood result = validator.validateFood(
        food(grams: 150, calories: 229, protein: 46, carbs: 0, fat: 5),
        notes,
      );

      expect(result.nutrition.proteinG, closeTo(46, 0.01));
      expect(notes, isEmpty);
    });
  });

  group('Sanity ranges', () {
    test('zeroes negative values', () {
      final List<ValidationNote> notes = <ValidationNote>[];
      final DetectedFood result = validator.validateFood(
        food(calories: -500, protein: -10, carbs: -10, fat: -5),
        notes,
      );

      expect(result.nutrition.calories, 0);
      expect(result.nutrition.proteinG, 0);
      expect(result.nutrition.carbsG, 0);
      expect(result.nutrition.fatG, 0);
    });

    test('zeroes NaN and infinity', () {
      final List<ValidationNote> notes = <ValidationNote>[];
      final DetectedFood result = validator.validateFood(
        food(
          calories: double.nan,
          protein: double.infinity,
          fat: double.negativeInfinity,
        ),
        notes,
      );

      expect(result.nutrition.calories.isFinite, isTrue);
      expect(result.nutrition.proteinG.isFinite, isTrue);
      expect(result.nutrition.fatG.isFinite, isTrue);
    });

    test('resets an absurd portion weight to 100 g', () {
      final List<ValidationNote> notes = <ValidationNote>[];
      final DetectedFood result =
          validator.validateFood(food(grams: 50000), notes);

      expect(result.estimatedGrams, 100);
      expect(notes.first.reason, contains('out of range'));
    });

    test('clamps confidence into 0..1', () {
      final List<ValidationNote> notes = <ValidationNote>[];
      expect(
        validator.validateFood(food(confidence: 7.5), notes).confidence,
        1.0,
      );
      expect(
        validator.validateFood(food(confidence: -3), notes).confidence,
        0.0,
      );
    });

    test('caps fiber at the carbohydrate figure', () {
      // Fiber is a subset of carbohydrate and cannot exceed it.
      final List<ValidationNote> notes = <ValidationNote>[];
      final DetectedFood result =
          validator.validateFood(food(carbs: 10, fiber: 40), notes);

      expect(
        result.nutrition.fiberG,
        lessThanOrEqualTo(result.nutrition.carbsG),
      );
    });
  });

  group('Totals', () {
    test('discards the model total and recomputes from items', () {
      final ScanResult result = validator.validate(scanOf(<DetectedFood>[
        food(
          name: 'Chicken',
          grams: 150,
          calories: 229,
          protein: 46,
          carbs: 0,
          fat: 5,
        ),
        food(
          name: 'Rice',
          grams: 200,
          calories: 260,
          protein: 5,
          carbs: 56,
          fat: 1,
        ),
      ],),);

      // The injected 99999 total must be gone.
      expect(result.total.calories, closeTo(489, 0.5));
      expect(result.total.proteinG, closeTo(51, 0.5));
      expect(result.total.carbsG, closeTo(56, 0.5));
    });

    test('empty food list yields a zero total and unidentifiable status', () {
      final ScanResult result = validator.validate(scanOf(const <DetectedFood>[]));

      expect(result.total.calories, 0);
      expect(result.status, ScanStatus.unidentifiable);
    });

    test('drops entries with no mass and no calories', () {
      final ScanResult result = validator.validate(scanOf(<DetectedFood>[
        food(name: 'Real food'),
        food(
          name: 'Phantom',
          grams: 0,
          calories: 0,
          protein: 0,
          carbs: 0,
          fat: 0,
        ),
      ],),);

      expect(result.foods, hasLength(1));
      expect(result.foods.single.name, 'Real food');
    });
  });

  group('Review gating', () {
    test('low mean confidence forces review even when status is ok', () {
      final ScanResult result = validator.validate(scanOf(<DetectedFood>[
        food(confidence: 0.2),
        food(confidence: 0.3),
      ],),);

      expect(
        result.meanConfidence,
        lessThan(ScanResult.kLowConfidenceThreshold),
      );
      expect(result.needsReview, isTrue);
    });

    test('high confidence with ok status does not require review', () {
      final ScanResult result = validator.validate(scanOf(<DetectedFood>[
        food(confidence: 0.85),
        food(confidence: 0.9),
      ],),);

      expect(result.needsReview, isFalse);
    });

    test('unidentifiable status always requires review', () {
      final ScanResult base =
          validator.validate(scanOf(<DetectedFood>[food(confidence: 0.99)]));
      final ScanResult flagged =
          base.copyWith(status: ScanStatus.unidentifiable);

      expect(flagged.needsReview, isTrue);
    });
  });

  group('Portion rescaling', () {
    test('scales nutrition proportionally when grams change', () {
      final DetectedFood original = food(
        grams: 100,
        calories: 200,
        protein: 20,
        carbs: 10,
        fat: 8,
      );
      final DetectedFood doubled = original.withGrams(200);

      expect(doubled.estimatedGrams, 200);
      expect(doubled.nutrition.calories, closeTo(400, 0.01));
      expect(doubled.nutrition.proteinG, closeTo(40, 0.01));
      expect(doubled.nutrition.fatG, closeTo(16, 0.01));
    });

    test('handles a zero starting weight without dividing by zero', () {
      final DetectedFood zeroed = food(grams: 0).withGrams(150);

      expect(zeroed.estimatedGrams, 150);
      expect(zeroed.nutrition.calories.isFinite, isTrue);
    });
  });

  group('JSON coercion', () {
    test('parses unit-suffixed strings the model sometimes returns', () {
      final DetectedFood parsed = DetectedFood.fromJson(<String, dynamic>{
        'name': '  Grilled chicken  ',
        'estimated_grams': '150 g',
        'calories': '248 kcal',
        'protein_g': 46,
        'carbs_g': 0,
        'fat_g': 5.5,
        'confidence': 0.82,
      });

      expect(parsed.name, 'Grilled chicken');
      expect(parsed.estimatedGrams, 150);
      expect(parsed.nutrition.calories, 248);
      expect(parsed.nutrition.fatG, 5.5);
    });

    test('substitutes a placeholder for a missing name', () {
      final DetectedFood parsed = DetectedFood.fromJson(<String, dynamic>{
        'estimated_grams': 100,
      });

      expect(parsed.name, 'Unknown item');
    });

    test('unknown status strings degrade to lowConfidence, never ok', () {
      expect(ScanStatusX.parse('banana'), ScanStatus.lowConfidence);
      expect(ScanStatusX.parse(null), ScanStatus.lowConfidence);
      expect(ScanStatusX.parse('ok'), ScanStatus.ok);
      expect(ScanStatusX.parse('unidentifiable'), ScanStatus.unidentifiable);
    });
  });
}
