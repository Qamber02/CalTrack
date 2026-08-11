import 'nutrition.dart';

/// Default daily water target in millilitres, in force until a goal row records
/// one explicitly.
///
/// The canonical definition. The constructor default below, the
/// [DailyGoal.fromMap] fallback and `kDefaultWaterTargetMl` in providers.dart
/// all resolve here, so the value that gets *stored* cannot drift away from the
/// value that gets *displayed* — previously three independent `2500` literals
/// that agreed only by coincidence.
const int kDefaultGoalWaterMl = 2500;

/// Bounds on a stored water target.
///
/// The lower bound is non-zero because the target is used as a divisor when the
/// dashboard renders progress; the upper bound is well past any plausible daily
/// intake and exists to keep a fat-fingered entry from making the progress bar
/// meaningless.
const int kMinWaterTargetMl = 250;
const int kMaxWaterTargetMl = 10000;

class DailyGoal {
  const DailyGoal({
    required this.date,
    required this.target,
    this.waterMl = kDefaultGoalWaterMl,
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
      waterMl: map['waterMl'] as int? ?? kDefaultGoalWaterMl,
      isCustom: map['isCustom'] == 1,
    );
  }
}
