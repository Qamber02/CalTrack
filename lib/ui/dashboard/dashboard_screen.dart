import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/tokens.dart';
import '../../data/models/food_entry.dart';
import '../../data/models/nutrition.dart';
import '../../providers/providers.dart';
import '../widgets/app_widgets.dart';
import '../widgets/calorie_ring_painter.dart';
import '../widgets/macro_bar.dart';
import '../widgets/skeleton_loader.dart';

class DashboardScreen extends ConsumerWidget {
  const DashboardScreen({
    super.key,
    required this.onOpenScanner,
    required this.onOpenAssistant,
    required this.onNavigateToTab,
  });

  final VoidCallback onOpenScanner;
  final VoidCallback onOpenAssistant;
  final void Function(int index) onNavigateToTab;

  static const int _diaryTabIndex = 1;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final Nutrition goal =
        ref.watch(dailyGoalProvider).asData?.value.target ?? kFallbackTarget;
    final Nutrition consumed = ref.watch(consumedTodayProvider);
    final AsyncValue<Map<MealSlot, List<FoodEntry>>> bySlotAsync =
        ref.watch(dailyEntriesBySlotProvider);
    final int water = ref.watch(waterProvider);
    final int waterTarget = ref.watch(waterTargetProvider);

    return ScreenScaffold(
      title: 'CalTrack',
      subtitle: "Today's nutrition & progress",
      leading: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: Image.asset(
          'assets/icon/app_logo.png',
          width: 28,
          height: 28,
          fit: BoxFit.cover,
        ),
      ),
      actions: <Widget>[
        IconButton(
          icon: const Icon(Icons.auto_awesome_rounded),
          tooltip: 'Nutrition assistant',
          onPressed: onOpenAssistant,
        ),
      ],
      onRefresh: () async {
        ref.invalidate(dailyEntriesProvider);
        ref.invalidate(dailyGoalProvider);
      },
      slivers: <Widget>[
        SliverPageSection(
          children: <Widget>[
            Center(
              child: RepaintBoundary(
                child: HeroCalorieRing(
                  consumed: consumed.calories,
                  target: goal.calories,
                ),
              ),
            ),
            AppCard(
              elevated: true,
              glass: true,
              child: MacroSummaryRow(
                proteinConsumed: consumed.proteinG,
                proteinTarget: goal.proteinG,
                carbsConsumed: consumed.carbsG,
                carbsTarget: goal.carbsG,
                fatConsumed: consumed.fatG,
                fatTarget: goal.fatG,
              ),
            ),
            const SectionHeader(label: "Today's meals"),
            _MealSlotList(
              bySlotAsync: bySlotAsync,
              onOpenDiary: () => onNavigateToTab(_diaryTabIndex),
            ),
            const SectionHeader(label: 'Water'),
            _WaterCard(
              amountMl: water,
              targetMl: waterTarget,
              onAdd: () => ref.read(waterProvider.notifier).addWater(250),
              onRemove: () => ref.read(waterProvider.notifier).addWater(-250),
            ),
          ],
        ),
      ],
    );
  }
}

/// Four meal slots with their real entries.
///
/// Slot membership comes from [dailyEntriesBySlotProvider]; this previously
/// filtered with `where((e) => true)`, so every entry appeared under all four
/// headings with identical totals.
class _MealSlotList extends StatelessWidget {
  const _MealSlotList({required this.bySlotAsync, required this.onOpenDiary});

  final AsyncValue<Map<MealSlot, List<FoodEntry>>> bySlotAsync;
  final VoidCallback onOpenDiary;

  @override
  Widget build(BuildContext context) {
    final TextTheme textTheme = context.text;
    final AppColors colors = context.colors;

    return bySlotAsync.when(
      loading: () => const Column(
        children: <Widget>[
          SkeletonCard(),
          SizedBox(height: Space.sm),
          SkeletonCard(),
          SizedBox(height: Space.sm),
          SkeletonCard(),
          SizedBox(height: Space.sm),
          SkeletonCard(),
        ],
      ),
      error: (Object error, StackTrace stack) => const AppCard(
        child: EmptyState(
          icon: Icons.error_outline_rounded,
          message: "Couldn't load today's meals.",
          compact: true,
        ),
      ),
      data: (Map<MealSlot, List<FoodEntry>> bySlot) {
        return Column(
          children: <Widget>[
            for (final MealSlot slot in MealSlot.values) ...<Widget>[
              AppCard(
                onTap: onOpenDiary,
                glass: true,
                padding: const EdgeInsets.symmetric(
                  horizontal: Space.lg,
                  vertical: Space.md,
                ),
                child: StatRow(
                  label: slot.label,
                  caption: _caption(bySlot[slot] ?? const <FoodEntry>[]),
                  value: '${_kcal(bySlot[slot] ?? const <FoodEntry>[]).round()}'
                      ' kcal',
                  valueStyle: textTheme.titleMedium,
                  valueColor: (bySlot[slot] ?? const <FoodEntry>[]).isEmpty
                      ? colors.textTertiary
                      : colors.textPrimary,
                ),
              ),
              if (slot != MealSlot.values.last)
                const SizedBox(height: Space.sm),
            ],
          ],
        );
      },
    );
  }

  static double _kcal(List<FoodEntry> entries) => entries.fold<double>(
        0,
        (double acc, FoodEntry e) => acc + e.nutrition.calories,
      );

  static String _caption(List<FoodEntry> entries) {
    if (entries.isEmpty) return 'Nothing logged';
    if (entries.length == 1) return entries.first.name;
    return '${entries.first.name} +${entries.length - 1} more';
  }
}

class _WaterCard extends StatelessWidget {
  const _WaterCard({
    required this.amountMl,
    required this.targetMl,
    required this.onAdd,
    required this.onRemove,
  });

  final int amountMl;

  /// The user's real target from `daily_goal.waterMl`, resolved by
  /// [waterTargetProvider]. Passed in rather than watched here so this card
  /// stays presentational, matching how [amountMl] arrives.
  final int targetMl;

  final VoidCallback onAdd;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    final TextTheme textTheme = context.text;
    final double ratio = (amountMl / targetMl).clamp(0.0, 1.0).toDouble();

    return AppCard(
      elevated: true,
      glass: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(Icons.water_drop_rounded, color: colors.water, size: 20),
              const SizedBox(width: Space.sm),
              Expanded(
                child: Text(
                  '$amountMl ml',
                  style: textTheme.titleMedium,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Text(
                'of $targetMl ml',
                style: textTheme.bodySmall,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
          const SizedBox(height: Space.md),
          ClipRRect(
            borderRadius: BorderRadius.circular(Radii.pill),
            child: LinearProgressIndicator(
              value: ratio,
              minHeight: 6,
              backgroundColor: colors.border,
              valueColor: AlwaysStoppedAnimation<Color>(colors.water),
            ),
          ),
          const SizedBox(height: Space.md),
          Row(
            children: <Widget>[
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: amountMl <= 0 ? null : onRemove,
                  icon: const Icon(Icons.remove_rounded, size: 18),
                  label: const Text('250 ml'),
                ),
              ),
              const SizedBox(width: Space.md),
              Expanded(
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: colors.water,
                    foregroundColor: colors.onAccent,
                  ),
                  onPressed: onAdd,
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: const Text('250 ml'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
