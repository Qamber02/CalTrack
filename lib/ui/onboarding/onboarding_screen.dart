import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/tokens.dart';
import '../../data/models/profile.dart';
import '../../domain/targets.dart';
import '../../providers/providers.dart';
import '../widgets/app_widgets.dart';

class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key, required this.onCompleted});

  final VoidCallback onCompleted;

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  int _age = 25;
  BiologicalSex _sex = BiologicalSex.male;
  double _heightCm = 175;
  double _weightKg = 70;
  final double _targetWeightKg = 70;
  ActivityLevel _activity = ActivityLevel.moderatelyActive;
  WeightGoal _goal = WeightGoal.maintain;

  Profile get _currentProfile => Profile(
        age: _age,
        sex: _sex,
        heightCm: _heightCm,
        weightKg: _weightKg,
        targetWeightKg: _targetWeightKg,
        activityLevel: _activity,
        goal: _goal,
        createdAt: DateTime.now(),
      );

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = context.text;
    final profile = _currentProfile;

    final double bmr = TargetCalculator.calculateBmr(
      sex: profile.sex,
      weightKg: profile.weightKg,
      heightCm: profile.heightCm,
      age: profile.age,
    );

    final double tdee = TargetCalculator.calculateTdee(profile);
    final target = TargetCalculator.calculateTargetNutrition(profile);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Setup Your Profile'),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(Space.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Biometric Targets', style: textTheme.titleLarge),
            const SizedBox(height: Space.xs),
            Text(
              'Calculated using Mifflin-St Jeor BMR formula with safety floors (1200 female / 1500 male kcal).',
              style: textTheme.bodyMedium,
            ),
            const SizedBox(height: Space.xl),

            // Age & Sex
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    initialValue: _age.toString(),
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'Age'),
                    onChanged: (v) {
                      final val = int.tryParse(v);
                      if (val != null && val > 0) setState(() => _age = val);
                    },
                  ),
                ),
                const SizedBox(width: Space.md),
                Expanded(
                  child: DropdownButtonFormField<BiologicalSex>(
                    initialValue: _sex,
                    decoration: const InputDecoration(labelText: 'Sex'),
                    items: BiologicalSex.values
                        .map(
                          (s) => DropdownMenuItem(
                            value: s,
                            child: Text(s.name.toUpperCase()),
                          ),
                        )
                        .toList(),
                    onChanged: (v) {
                      if (v != null) setState(() => _sex = v);
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: Space.md),

            // Height & Weight
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    initialValue: _heightCm.toString(),
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'Height (cm)'),
                    onChanged: (v) {
                      final val = double.tryParse(v);
                      if (val != null && val > 0) setState(() => _heightCm = val);
                    },
                  ),
                ),
                const SizedBox(width: Space.md),
                Expanded(
                  child: TextFormField(
                    initialValue: _weightKg.toString(),
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'Current Weight (kg)'),
                    onChanged: (v) {
                      final val = double.tryParse(v);
                      if (val != null && val > 0) setState(() => _weightKg = val);
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: Space.md),

            // Activity & Goal
            DropdownButtonFormField<ActivityLevel>(
              initialValue: _activity,
              decoration: const InputDecoration(labelText: 'Activity Level'),
              items: ActivityLevel.values
                  .map(
                    (a) => DropdownMenuItem(
                      value: a,
                      child: Text(a.label),
                    ),
                  )
                  .toList(),
              onChanged: (v) {
                if (v != null) setState(() => _activity = v);
              },
            ),
            const SizedBox(height: Space.md),
            DropdownButtonFormField<WeightGoal>(
              initialValue: _goal,
              decoration: const InputDecoration(labelText: 'Primary Goal'),
              items: WeightGoal.values
                  .map(
                    (g) => DropdownMenuItem(
                      value: g,
                      child: Text(g.label),
                    ),
                  )
                  .toList(),
              onChanged: (v) {
                if (v != null) setState(() => _goal = v);
              },
            ),
            const SizedBox(height: Space.xl),

            // Calculated Targets Preview Card
            AppCard(
              elevated: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text('Calculated daily targets', style: textTheme.titleMedium),
                  const SizedBox(height: Space.xs),
                  Text(
                    'BMR ${bmr.round()} kcal · TDEE ${tdee.round()} kcal',
                    style: textTheme.bodySmall,
                  ),
                  const Divider(),
                  StatRow(
                    label: 'Target calories',
                    caption: 'Every figure here is an estimate and editable',
                    value: '${target.calories.round()} kcal',
                    valueColor: colors.accent,
                  ),
                  const SizedBox(height: Space.sm),
                  Text(
                    'P ${target.proteinG.round()}g · '
                    'C ${target.carbsG.round()}g · '
                    'F ${target.fatG.round()}g',
                    style: textTheme.bodyMedium,
                  ),
                ],
              ),
            ),
            const SizedBox(height: Space.xl),

            // Save & Start
            FilledButton(
              onPressed: () async {
                await ref.read(profileProvider.notifier).saveProfile(profile);
                widget.onCompleted();
              },
              child: const Text('Save profile and start tracking'),
            ),
            // Clears the system gesture bar.
            SizedBox(height: Space.lg + MediaQuery.viewPaddingOf(context).bottom),
          ],
        ),
      ),
    );
  }
}
