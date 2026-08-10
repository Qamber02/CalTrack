import 'dart:convert';

enum BiologicalSex { male, female }

enum ActivityLevel {
  sedentary, // 1.2
  lightlyActive, // 1.375
  moderatelyActive, // 1.55
  veryActive, // 1.725
  extraActive, // 1.9
}

extension ActivityLevelX on ActivityLevel {
  double get multiplier => switch (this) {
        ActivityLevel.sedentary => 1.2,
        ActivityLevel.lightlyActive => 1.375,
        ActivityLevel.moderatelyActive => 1.55,
        ActivityLevel.veryActive => 1.725,
        ActivityLevel.extraActive => 1.9,
      };

  String get label => switch (this) {
        ActivityLevel.sedentary => 'Sedentary (little or no exercise)',
        ActivityLevel.lightlyActive => 'Lightly active (1-3 days/week)',
        ActivityLevel.moderatelyActive => 'Moderately active (3-5 days/week)',
        ActivityLevel.veryActive => 'Very active (6-7 days/week)',
        ActivityLevel.extraActive => 'Extra active (hard physical job)',
      };
}

enum WeightGoal { lose, maintain, gain }

extension WeightGoalX on WeightGoal {
  double get factor => switch (this) {
        WeightGoal.lose => 0.80, // -20%
        WeightGoal.maintain => 1.0,
        WeightGoal.gain => 1.15, // +15%
      };

  String get label => switch (this) {
        WeightGoal.lose => 'Lose weight (-20% deficit)',
        WeightGoal.maintain => 'Maintain weight',
        WeightGoal.gain => 'Gain muscle (+15% surplus)',
      };
}

class Profile {
  const Profile({
    this.id = 1,
    required this.age,
    required this.sex,
    required this.heightCm,
    required this.weightKg,
    required this.targetWeightKg,
    required this.activityLevel,
    required this.goal,
    required this.createdAt,
  });

  final int id;
  final int age;
  final BiologicalSex sex;
  final double heightCm;
  final double weightKg;
  final double targetWeightKg;
  final ActivityLevel activityLevel;
  final WeightGoal goal;
  final DateTime createdAt;

  Profile copyWith({
    int? id,
    int? age,
    BiologicalSex? sex,
    double? heightCm,
    double? weightKg,
    double? targetWeightKg,
    ActivityLevel? activityLevel,
    WeightGoal? goal,
    DateTime? createdAt,
  }) {
    return Profile(
      id: id ?? this.id,
      age: age ?? this.age,
      sex: sex ?? this.sex,
      heightCm: heightCm ?? this.heightCm,
      weightKg: weightKg ?? this.weightKg,
      targetWeightKg: targetWeightKg ?? this.targetWeightKg,
      activityLevel: activityLevel ?? this.activityLevel,
      goal: goal ?? this.goal,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  Map<String, dynamic> toMap() {
    return <String, dynamic>{
      'id': id,
      'age': age,
      'sex': sex.name,
      'heightCm': heightCm,
      'weightKg': weightKg,
      'targetWeightKg': targetWeightKg,
      'activityLevel': activityLevel.name,
      'goal': goal.name,
      'createdAt': createdAt.toIso8601String(),
    };
  }

  factory Profile.fromMap(Map<String, dynamic> map) {
    return Profile(
      id: map['id'] as int? ?? 1,
      age: map['age'] as int,
      sex: BiologicalSex.values.firstWhere(
        (e) => e.name == map['sex'],
        orElse: () => BiologicalSex.male,
      ),
      heightCm: (map['heightCm'] as num).toDouble(),
      weightKg: (map['weightKg'] as num).toDouble(),
      targetWeightKg: (map['targetWeightKg'] as num).toDouble(),
      activityLevel: ActivityLevel.values.firstWhere(
        (e) => e.name == map['activityLevel'],
        orElse: () => ActivityLevel.moderatelyActive,
      ),
      goal: WeightGoal.values.firstWhere(
        (e) => e.name == map['goal'],
        orElse: () => WeightGoal.maintain,
      ),
      createdAt: DateTime.parse(map['createdAt'] as String),
    );
  }

  String toJson() => jsonEncode(toMap());
  factory Profile.fromJson(String source) => Profile.fromMap(jsonDecode(source) as Map<String, dynamic>);
}
