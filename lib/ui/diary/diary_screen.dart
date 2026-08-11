import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/theme/tokens.dart';
import '../../data/models/food_entry.dart';
import '../../data/models/nutrition.dart';
import '../../providers/providers.dart';
import '../widgets/app_widgets.dart';
import '../widgets/skeleton_loader.dart';
import 'food_library_sheet.dart';

class DiaryScreen extends ConsumerWidget {
  const DiaryScreen({super.key});

  void _changeDate(WidgetRef ref, int days) {
    final DateTime dt = DateTime.parse(ref.read(selectedDateProvider));
    ref.read(selectedDateProvider.notifier).state =
        DateFormat('yyyy-MM-dd').format(dt.add(Duration(days: days)));
  }

  Future<void> _pickDate(BuildContext context, WidgetRef ref) async {
    final DateTime dt = DateTime.parse(ref.read(selectedDateProvider));

    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: dt,
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );

    if (picked != null) {
      ref.read(selectedDateProvider.notifier).state =
          DateFormat('yyyy-MM-dd').format(picked);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final String dateStr = ref.watch(selectedDateProvider);
    final Nutrition goal =
        ref.watch(dailyGoalProvider).asData?.value.target ?? kFallbackTarget;
    final Nutrition consumed = ref.watch(consumedTodayProvider);
    final AsyncValue<Map<MealSlot, List<FoodEntry>>> bySlotAsync =
        ref.watch(dailyEntriesBySlotProvider);

    final DateTime date = DateTime.parse(dateStr);
    final String today = DateFormat('yyyy-MM-dd').format(DateTime.now());
    final bool isToday = dateStr == today;

    return ScreenScaffold(
      title: 'Diary',
      subtitle: isToday
          ? 'Today · ${DateFormat('MMM d').format(date)}'
          : DateFormat('EEEE, MMM d').format(date),
      onRefresh: () async {
        ref.invalidate(dailyEntriesProvider);
        ref.invalidate(dailyGoalProvider);
      },
      actions: <Widget>[
        IconButton(
          icon: const Icon(Icons.chevron_left_rounded),
          tooltip: 'Previous day',
          onPressed: () => _changeDate(ref, -1),
        ),
        IconButton(
          icon: const Icon(Icons.calendar_today_rounded),
          tooltip: 'Choose date',
          onPressed: () => _pickDate(context, ref),
        ),
        IconButton(
          icon: const Icon(Icons.chevron_right_rounded),
          // Logging into the future is meaningless, so cap at today.
          tooltip: isToday ? 'Already on today' : 'Next day',
          onPressed: isToday ? null : () => _changeDate(ref, 1),
        ),
      ],
      slivers: <Widget>[
        SliverPageSection(
          children: <Widget>[
            _DayTotalCard(consumed: consumed, goal: goal),
            ...bySlotAsync.when(
              loading: () => <Widget>[
                const SkeletonCard(),
                const SizedBox(height: Space.sm),
                const SkeletonCard(),
                const SizedBox(height: Space.sm),
                const SkeletonCard(),
                const SizedBox(height: Space.sm),
                const SkeletonCard(),
              ],
              error: (Object e, StackTrace s) => <Widget>[
                const AppCard(
                  child: EmptyState(
                    icon: Icons.error_outline_rounded,
                    message: "Couldn't load this day's entries.",
                    compact: true,
                  ),
                ),
              ],
              data: (Map<MealSlot, List<FoodEntry>> bySlot) => <Widget>[
                for (final MealSlot slot in MealSlot.values)
                  _MealSection(
                    slot: slot,
                    entries: bySlot[slot] ?? const <FoodEntry>[],
                  ),
              ],
            ),
          ],
        ),
      ],
    );
  }
}

class _DayTotalCard extends StatelessWidget {
  const _DayTotalCard({required this.consumed, required this.goal});

  final Nutrition consumed;
  final Nutrition goal;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    final bool isOver = consumed.calories > goal.calories;

    return AppCard(
      elevated: true,
      glass: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          StatRow(
            label: "Day's total",
            value: '${consumed.calories.round()} / ${goal.calories.round()}',
            caption: 'kcal',
            valueColor: isOver ? colors.warning : colors.accent,
          ),
          const SizedBox(height: Space.md),
          // A wrapping Wrap rather than a fixed Row: three macro pairs on one
          // line overflow narrow screens and any raised text scale.
          Wrap(
            spacing: Space.md,
            runSpacing: Space.xs,
            children: <Widget>[
              _MacroChip(
                kind: MacroKind.protein,
                consumed: consumed.proteinG,
                target: goal.proteinG,
              ),
              _MacroChip(
                kind: MacroKind.carbs,
                consumed: consumed.carbsG,
                target: goal.carbsG,
              ),
              _MacroChip(
                kind: MacroKind.fat,
                consumed: consumed.fatG,
                target: goal.fatG,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _MacroChip extends StatelessWidget {
  const _MacroChip({
    required this.kind,
    required this.consumed,
    required this.target,
  });

  final MacroKind kind;
  final double consumed;
  final double target;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    final TextTheme textTheme = context.text;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Container(
          width: Space.sm,
          height: Space.sm,
          decoration: BoxDecoration(
            color: colors.macro(kind),
            shape: BoxShape.circle,
          ),
        ),
        const SizedBox(width: Space.xs),
        Text(
          '${kind.shortLabel} ${consumed.round()}/${target.round()}g',
          style: textTheme.bodySmall,
        ),
      ],
    );
  }
}
class _MealSection extends ConsumerWidget {
  const _MealSection({required this.slot, required this.entries});

  final MealSlot slot;
  final List<FoodEntry> entries;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppColors colors = context.colors;
    final TextTheme textTheme = context.text;

    final double slotKcal = entries.fold<double>(
      0,
      (double acc, FoodEntry e) => acc + e.nutrition.calories,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        SectionHeader(
          label: slot.label,
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                '${slotKcal.round()} kcal',
                style: textTheme.labelMedium?.copyWith(color: colors.textSecondary),
              ),
              const SizedBox(width: Space.xs),
              IconButton(
                icon: const Icon(Icons.add_circle_outline_rounded, size: 20),
                tooltip: 'Add food to ${slot.label}',
                onPressed: () => FoodLibrarySheet.show(context, slot),
              ),
            ],
          ),
        ),
        AppCard(
          glass: true,
          padding: EdgeInsets.zero,
          child: entries.isEmpty
              ? EmptyState(
                  icon: Icons.no_meals_rounded,
                  message: 'Nothing logged for ${slot.label.toLowerCase()}',
                  compact: true,
                )
              : Column(
                  children: <Widget>[
                    for (int i = 0; i < entries.length; i++) ...<Widget>[
                      if (i > 0)
                        Divider(
                          height: 1,
                          thickness: 1,
                          color: colors.border,
                          indent: Space.lg,
                          endIndent: Space.lg,
                        ),
                      _EntryTile(entry: entries[i], slot: slot, index: i),
                    ],
                  ],
                ),
        ),
      ],
    );
  }
}

class _EntryTile extends ConsumerWidget {
  const _EntryTile({
    required this.entry,
    required this.slot,
    required this.index,
  });

  final FoodEntry entry;
  final MealSlot slot;
  final int index;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppColors colors = context.colors;
    final TextTheme textTheme = context.text;

    return Dismissible(
      key: ValueKey<String>('entry-${entry.id ?? index}-${entry.name}'),
      direction: DismissDirection.endToStart,
      background: Container(
        color: colors.danger,
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: Space.lg),
        child: Icon(Icons.delete_rounded, color: colors.onAccent),
      ),
      onDismissed: (DismissDirection _) {
        final int? id = entry.id;
        if (id == null) return;

        ref.read(dailyEntriesProvider.notifier).deleteFoodEntry(id);
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text('Deleted "${entry.name}"'),
              action: SnackBarAction(
                label: 'Undo',
                onPressed: () {
                  ref.read(dailyEntriesProvider.notifier).addFoodEntry(
                        slot: slot,
                        name: entry.name,
                        grams: entry.grams,
                        serving: entry.serving,
                        nutrition: entry.nutrition,
                        aiEstimateJson: entry.aiEstimateJson,
                        scanId: entry.scanId,
                      );
                },
              ),
            ),
          );
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: Space.lg,
          vertical: Space.md,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Flexible(
                        child: Text(
                          entry.name,
                          style: textTheme.titleMedium,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (entry.wasAiGenerated) ...<Widget>[
                        const SizedBox(width: Space.xs),
                        Tooltip(
                          message: 'Estimated by AI',
                          child: Icon(
                            Icons.auto_awesome_rounded,
                            size: 14,
                            color: colors.accent,
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: Space.xxs),
                  Text(
                    '${entry.grams.round()}g · P ${entry.nutrition.proteinG.round()}g '
                    'C ${entry.nutrition.carbsG.round()}g '
                    'F ${entry.nutrition.fatG.round()}g',
                    style: textTheme.bodySmall,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            const SizedBox(width: Space.md),
            Text(
              '${entry.nutrition.calories.round()} kcal',
              style: textTheme.labelLarge,
              maxLines: 1,
            ),
          ],
        ),
      ),
    );
  }
}
