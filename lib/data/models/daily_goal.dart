import 'nutrition.dart';

class DailyGoal {
  const DailyGoal({
    required this.date,
    required this.target,
    this.waterMl = 2500,
    this.isCustom = false,
  });

  /// YYYY-MM-DD format primary key
  final String date;
  final Nutrition target;
  final int waterMl;
  final bool isCustom;

  DailyGoal copyWith({
    String? date,
    Nutrition? target,
    int? waterMl,
    bool? isCustom,
  }) {
    return DailyGoal(
      date: date ?? this.date,
      target: target ?? this.target,
      waterMl: waterMl ?? this.waterMl,
      isCustom: isCustom ?? this.isCustom,
    );
  }

  Map<String, dynamic> toMap() {
    return <String, dynamic>{
      'date': date,
      'calories': target.calories,
      'proteinG': target.proteinG,
      'carbsG': target.carbsG,
      'fatG': target.fatG,
      'waterMl': waterMl,
      'isCustom': isCustom ? 1 : 0,
    };
  }

  factory DailyGoal.fromMap(Map<String, dynamic> map) {
    return DailyGoal(
      date: map['date'] as String,
      target: Nutrition(
        calories: (map['calories'] as num).toDouble(),
        proteinG: (map['proteinG'] as num).toDouble(),
        carbsG: (map['carbsG'] as num).toDouble(),
        fatG: (map['fatG'] as num).toDouble(),
      ),
      waterMl: map['waterMl'] as int? ?? 2500,
      isCustom: map['isCustom'] == 1,
    );
  }
}
