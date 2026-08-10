import 'dart:convert';

import 'nutrition.dart';

class Meal {
  const Meal({
    this.id,
    required this.date,
    required this.slot,
  });

  final int? id;
  final String date; // YYYY-MM-DD
  final MealSlot slot;

  Map<String, dynamic> toMap() {
    return <String, dynamic>{
      if (id != null) 'id': id,
      'date': date,
      'slot': slot.name,
    };
  }

  factory Meal.fromMap(Map<String, dynamic> map) {
    return Meal(
      id: map['id'] as int?,
      date: map['date'] as String,
      slot: MealSlotX.fromName(map['slot'] as String),
    );
  }
}

class FoodEntry {
  const FoodEntry({
    this.id,
    required this.mealId,
    this.foodId,
    required this.name,
    required this.grams,
    this.serving,
    required this.nutrition,
    this.aiEstimateJson,
    this.scanId,
    required this.createdAt,
    this.slot,
  });

  final int? id;
  final int mealId;
  final int? foodId;
  final String name;
  final double grams;
  final String? serving;
  final Nutrition nutrition;
  final String? aiEstimateJson;
  final int? scanId;
  final DateTime createdAt;

  /// Which meal this entry belongs to, joined from the `meal` row.
  ///
  /// Not a column on `food_entry` — the slot lives on `meal`, and this is
  /// populated only by queries that join it (see [FoodEntryDao.getEntriesForDate]).
  /// Deliberately excluded from [toMap] so writes never reference a column that
  /// does not exist.
  final MealSlot? slot;

  /// Parsed original AI estimate if created from scan.
  Nutrition? get originalAiEstimate {
    if (aiEstimateJson == null || aiEstimateJson!.isEmpty) return null;
    try {
      final Map<String, dynamic> map = jsonDecode(aiEstimateJson!) as Map<String, dynamic>;
      return Nutrition.fromJson(map);
    } catch (_) {
      return null;
    }
  }

  bool get wasAiGenerated => aiEstimateJson != null;

  FoodEntry copyWith({
    int? id,
    int? mealId,
    int? foodId,
    String? name,
    double? grams,
    String? serving,
    Nutrition? nutrition,
    String? aiEstimateJson,
    int? scanId,
    DateTime? createdAt,
    MealSlot? slot,
  }) {
    return FoodEntry(
      id: id ?? this.id,
      mealId: mealId ?? this.mealId,
      foodId: foodId ?? this.foodId,
      name: name ?? this.name,
      grams: grams ?? this.grams,
      serving: serving ?? this.serving,
      nutrition: nutrition ?? this.nutrition,
      aiEstimateJson: aiEstimateJson ?? this.aiEstimateJson,
      scanId: scanId ?? this.scanId,
      createdAt: createdAt ?? this.createdAt,
      slot: slot ?? this.slot,
    );
  }

  /// Persisted columns only. [slot] is intentionally absent — it belongs to the
  /// joined `meal` row, and writing it here would fail the insert.
  Map<String, dynamic> toMap() {
    return <String, dynamic>{
      if (id != null) 'id': id,
      'mealId': mealId,
      'foodId': foodId,
      'name': name,
      'grams': grams,
      'serving': serving,
      'calories': nutrition.calories,
      'proteinG': nutrition.proteinG,
      'carbsG': nutrition.carbsG,
      'fatG': nutrition.fatG,
      'fiberG': nutrition.fiberG,
      'aiEstimateJson': aiEstimateJson,
      'scanId': scanId,
      'createdAt': createdAt.toIso8601String(),
    };
  }

  factory FoodEntry.fromMap(Map<String, dynamic> map) {
    final Object? rawSlot = map['slot'];
    return FoodEntry(
      id: map['id'] as int?,
      mealId: map['mealId'] as int,
      foodId: map['foodId'] as int?,
      name: map['name'] as String,
      grams: (map['grams'] as num).toDouble(),
      serving: map['serving'] as String?,
      nutrition: Nutrition(
        calories: (map['calories'] as num).toDouble(),
        proteinG: (map['proteinG'] as num).toDouble(),
        carbsG: (map['carbsG'] as num).toDouble(),
        fatG: (map['fatG'] as num).toDouble(),
        fiberG: (map['fiberG'] as num? ?? 0).toDouble(),
      ),
      aiEstimateJson: map['aiEstimateJson'] as String?,
      scanId: map['scanId'] as int?,
      createdAt: DateTime.parse(map['createdAt'] as String),
      slot: rawSlot is String ? MealSlotX.fromName(rawSlot) : null,
    );
  }
}
