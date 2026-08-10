import 'nutrition.dart';

class WeightLog {
  const WeightLog({
    this.id,
    required this.date,
    required this.weightKg,
  });

  final int? id;
  final String date; // YYYY-MM-DD
  final double weightKg;

  Map<String, dynamic> toMap() {
    return <String, dynamic>{
      if (id != null) 'id': id,
      'date': date,
      'weightKg': weightKg,
    };
  }

  factory WeightLog.fromMap(Map<String, dynamic> map) {
    return WeightLog(
      id: map['id'] as int?,
      date: map['date'] as String,
      weightKg: (map['weightKg'] as num).toDouble(),
    );
  }
}

class WaterLog {
  const WaterLog({
    this.id,
    required this.date,
    required this.amountMl,
  });

  final int? id;
  final String date; // YYYY-MM-DD
  final int amountMl;

  Map<String, dynamic> toMap() {
    return <String, dynamic>{
      if (id != null) 'id': id,
      'date': date,
      'amountMl': amountMl,
    };
  }

  factory WaterLog.fromMap(Map<String, dynamic> map) {
    return WaterLog(
      id: map['id'] as int?,
      date: map['date'] as String,
      amountMl: map['amountMl'] as int,
    );
  }
}

/// Food library item for recent/reused custom foods (macros per 100g).
class FoodItem {
  const FoodItem({
    this.id,
    required this.name,
    required this.per100g,
    this.isCustom = true,
    required this.lastUsedAt,
  });

  final int? id;
  final String name;
  final Nutrition per100g;
  final bool isCustom;
  final DateTime lastUsedAt;

  Map<String, dynamic> toMap() {
    return <String, dynamic>{
      if (id != null) 'id': id,
      'name': name,
      'calories': per100g.calories,
      'proteinG': per100g.proteinG,
      'carbsG': per100g.carbsG,
      'fatG': per100g.fatG,
      'fiberG': per100g.fiberG,
      'isCustom': isCustom ? 1 : 0,
      'lastUsedAt': lastUsedAt.toIso8601String(),
    };
  }

  factory FoodItem.fromMap(Map<String, dynamic> map) {
    return FoodItem(
      id: map['id'] as int?,
      name: map['name'] as String,
      per100g: Nutrition(
        calories: (map['calories'] as num).toDouble(),
        proteinG: (map['proteinG'] as num).toDouble(),
        carbsG: (map['carbsG'] as num).toDouble(),
        fatG: (map['fatG'] as num).toDouble(),
        fiberG: (map['fiberG'] as num? ?? 0).toDouble(),
      ),
      isCustom: map['isCustom'] == 1,
      lastUsedAt: DateTime.parse(map['lastUsedAt'] as String),
    );
  }
}
