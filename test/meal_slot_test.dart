import 'package:caltracker/data/models/food_entry.dart';
import 'package:caltracker/data/models/nutrition.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('MealSlotX.forHour', () {
    // Boundaries per the implementation: <11 breakfast, <16 lunch,
    // <22 dinner, else snacks.
    test('maps morning hours to breakfast', () {
      for (final int hour in <int>[0, 5, 7, 10]) {
        expect(MealSlotX.forHour(hour), MealSlot.breakfast, reason: 'hour $hour');
      }
    });

    test('maps midday hours to lunch', () {
      for (final int hour in <int>[11, 12, 15]) {
        expect(MealSlotX.forHour(hour), MealSlot.lunch, reason: 'hour $hour');
      }
    });

    test('maps evening hours to dinner', () {
      for (final int hour in <int>[16, 19, 21]) {
        expect(MealSlotX.forHour(hour), MealSlot.dinner, reason: 'hour $hour');
      }
    });

    test('maps late night to snacks', () {
      for (final int hour in <int>[22, 23]) {
        expect(MealSlotX.forHour(hour), MealSlot.snacks, reason: 'hour $hour');
      }
    });

    test('every slot has a distinct label', () {
      final Set<String> labels =
          MealSlot.values.map((MealSlot s) => s.label).toSet();
      expect(labels.length, MealSlot.values.length);
    });

    test('fromName round-trips and falls back safely', () {
      for (final MealSlot slot in MealSlot.values) {
        expect(MealSlotX.fromName(slot.name), slot);
      }
      expect(MealSlotX.fromName('not-a-slot'), MealSlot.snacks);
    });
  });

  group('FoodEntry slot plumbing', () {
    Map<String, dynamic> row({String? slot}) => <String, dynamic>{
          'id': 1,
          'mealId': 4,
          'name': 'Grilled chicken',
          'grams': 150.0,
          'calories': 248.0,
          'proteinG': 46.0,
          'carbsG': 0.0,
          'fatG': 5.0,
          'fiberG': 0.0,
          'createdAt': '2026-08-10T12:00:00.000',
          if (slot != null) 'slot': slot,
        };

    test('reads the joined slot column', () {
      final FoodEntry entry = FoodEntry.fromMap(row(slot: 'lunch'));
      expect(entry.slot, MealSlot.lunch);
      expect(entry.name, 'Grilled chicken');
    });

    test('slot is null when the query did not join it', () {
      expect(FoodEntry.fromMap(row()).slot, isNull);
    });

    test('an unknown slot value falls back instead of throwing', () {
      expect(FoodEntry.fromMap(row(slot: 'brunch')).slot, MealSlot.snacks);
    });

    test('toMap NEVER writes slot', () {
      // `food_entry` has no slot column — it lives on `meal`. Including it
      // would break every insert and update.
      final FoodEntry entry = FoodEntry.fromMap(row(slot: 'dinner'));
      expect(entry.slot, MealSlot.dinner);
      expect(entry.toMap().containsKey('slot'), isFalse);
    });

    test('copyWith preserves the slot', () {
      final FoodEntry entry = FoodEntry.fromMap(row(slot: 'breakfast'));
      expect(entry.copyWith(name: 'Oats').slot, MealSlot.breakfast);
    });

    test('round-trips through toMap without losing nutrition', () {
      final FoodEntry entry = FoodEntry.fromMap(row(slot: 'lunch'));
      final FoodEntry again = FoodEntry.fromMap(
        <String, dynamic>{...entry.toMap(), 'slot': 'lunch'},
      );

      expect(again.nutrition, entry.nutrition);
      expect(again.grams, entry.grams);
      expect(again.slot, MealSlot.lunch);
    });
  });

  group('Nutrition arithmetic', () {
    test('summing entries totals each macro', () {
      const Nutrition a = Nutrition(
        calories: 248,
        proteinG: 46,
        carbsG: 0,
        fatG: 5,
      );
      const Nutrition b = Nutrition(
        calories: 200,
        proteinG: 4,
        carbsG: 40,
        fatG: 2,
      );

      final Nutrition total = a + b;
      expect(total.calories, 448);
      expect(total.proteinG, 50);
      expect(total.carbsG, 40);
      expect(total.fatG, 7);
    });

    test('folding an empty list yields zero', () {
      final Nutrition total = <Nutrition>[].fold<Nutrition>(
        Nutrition.zero,
        (Nutrition acc, Nutrition n) => acc + n,
      );
      expect(total, Nutrition.zero);
    });
  });
}
