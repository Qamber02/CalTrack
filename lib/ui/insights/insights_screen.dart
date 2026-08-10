import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/theme/tokens.dart';
import '../../data/models/nutrition.dart';
import '../../providers/providers.dart';
import '../widgets/app_widgets.dart';

class InsightsScreen extends ConsumerWidget {
  const InsightsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final Nutrition goal =
        ref.watch(dailyGoalProvider).asData?.value.target ?? kFallbackTarget;
    final Nutrition consumed = ref.watch(consumedTodayProvider);
    final AsyncValue<List<DailyCalories>> trendAsync =
        ref.watch(weeklyCalorieTrendProvider);

    return ScreenScaffold(
      title: 'Insights',
      onRefresh: () async {
        ref.invalidate(weeklyCalorieTrendProvider);
        ref.invalidate(dailyEntriesProvider);
      },
      slivers: <Widget>[
        SliverPageSection(
          children: <Widget>[
            const SectionHeader(label: 'This week'),
            _WeeklyTrendCard(trendAsync: trendAsync, target: goal.calories),
            const SectionHeader(label: "Today's macro split"),
            _MacroSplitCard(consumed: consumed),
            const SectionHeader(label: 'Targets'),
            _TargetsCard(goal: goal, consumed: consumed),
          ],
        ),
      ],
    );
  }
}

class _WeeklyTrendCard extends StatelessWidget {
  const _WeeklyTrendCard({required this.trendAsync, required this.target});

  final AsyncValue<List<DailyCalories>> trendAsync;
  final double target;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    final TextTheme textTheme = context.text;

    return AppCard(
      child: trendAsync.when(
        loading: () => const SizedBox(
          height: 200,
          child: Center(child: CircularProgressIndicator()),
        ),
        error: (Object e, StackTrace s) => const EmptyState(
          icon: Icons.error_outline_rounded,
          message: "Couldn't load the weekly trend.",
          compact: true,
        ),
        data: (List<DailyCalories> days) {
          final bool hasData = days.any((DailyCalories d) => d.calories > 0);
          if (!hasData) {
            return const EmptyState(
              icon: Icons.bar_chart_rounded,
              message: 'Log a few meals and your weekly trend appears here.',
              compact: true,
            );
          }

          final double loggedAvg = _averageOfLoggedDays(days);
          final double maxY = <double>[
            target,
            ...days.map((DailyCalories d) => d.calories),
          ].reduce((double a, double b) => a > b ? a : b);

          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              StatRow(
                label: 'Daily average',
                caption: 'Across days with entries',
                value: '${loggedAvg.round()} kcal',
              ),
              const SizedBox(height: Space.lg),
              // Height scales with text size so labels are never clipped.
              SizedBox(
                height: 180 * MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.6),
                child: BarChart(
                  BarChartData(
                    alignment: BarChartAlignment.spaceAround,
                    maxY: maxY * 1.15,
                    borderData: FlBorderData(show: false),
                    gridData: const FlGridData(show: false),
                    barTouchData: BarTouchData(
                      touchTooltipData: BarTouchTooltipData(
                        getTooltipItem: (
                          BarChartGroupData group,
                          int groupIndex,
                          BarChartRodData rod,
                          int rodIndex,
                        ) {
                          return BarTooltipItem(
                            '${rod.toY.round()} kcal',
                            textTheme.bodySmall ?? const TextStyle(),
                          );
                        },
                      ),
                    ),
                    // A target reference line gives the bars meaning; without
                    // it the chart shows magnitude but not adherence.
                    extraLinesData: ExtraLinesData(
                      horizontalLines: <HorizontalLine>[
                        HorizontalLine(
                          y: target,
                          color: colors.textTertiary,
                          strokeWidth: 1,
                          dashArray: <int>[4, 4],
                        ),
                      ],
                    ),
                    titlesData: FlTitlesData(
                      leftTitles: const AxisTitles(
                        sideTitles: SideTitles(showTitles: false),
                      ),
                      rightTitles: const AxisTitles(
                        sideTitles: SideTitles(showTitles: false),
                      ),
                      topTitles: const AxisTitles(
                        sideTitles: SideTitles(showTitles: false),
                      ),
                      bottomTitles: AxisTitles(
                        sideTitles: SideTitles(
                          showTitles: true,
                          reservedSize: 28,
                          getTitlesWidget: (double value, TitleMeta meta) {
                            final int index = value.toInt();
                            if (index < 0 || index >= days.length) {
                              return const SizedBox.shrink();
                            }
                            return Padding(
                              padding: const EdgeInsets.only(top: Space.xs),
                              child: Text(
                                days[index].weekdayLabel,
                                style: textTheme.labelSmall,
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                    barGroups: <BarChartGroupData>[
                      for (int i = 0; i < days.length; i++)
                        BarChartGroupData(
                          x: i,
                          barRods: <BarChartRodData>[
                            BarChartRodData(
                              toY: days[i].calories,
                              width: 16,
                              borderRadius: BorderRadius.circular(Radii.sm),
                              color: days[i].calories > target
                                  ? colors.warning
                                  : colors.accent,
                            ),
                          ],
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: Space.sm),
              Row(
                children: <Widget>[
                  Container(width: 12, height: 2, color: colors.textTertiary),
                  const SizedBox(width: Space.xs),
                  Text(
                    'Target ${target.round()} kcal',
                    style: textTheme.bodySmall,
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }

  /// Averages only days that have entries.
  ///
  /// Including un-logged days as zeroes would make a perfectly on-target week
  /// look like a severe deficit.
  static double _averageOfLoggedDays(List<DailyCalories> days) {
    final Iterable<DailyCalories> logged =
        days.where((DailyCalories d) => d.calories > 0);
    if (logged.isEmpty) return 0;
    final double sum =
        logged.fold<double>(0, (double acc, DailyCalories d) => acc + d.calories);
    return sum / logged.length;
  }
}

class _MacroSplitCard extends StatelessWidget {
  const _MacroSplitCard({required this.consumed});

  final Nutrition consumed;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;

    final double proteinKcal = consumed.proteinG * 4;
    final double carbsKcal = consumed.carbsG * 4;
    final double fatKcal = consumed.fatG * 9;
    final double totalKcal = proteinKcal + carbsKcal + fatKcal;

    // An empty day previously rendered three equal thirds because each value
    // was clamped to a minimum of 1 — which reads as "you ate a balanced meal".
    if (totalKcal <= 0) {
      return const AppCard(
        child: EmptyState(
          icon: Icons.pie_chart_outline_rounded,
          message: 'No meals logged today yet.',
          compact: true,
        ),
      );
    }

    return AppCard(
      child: Column(
        children: <Widget>[
          SizedBox(
            height: 160,
            child: PieChart(
              PieChartData(
                sectionsSpace: 3,
                centerSpaceRadius: 44,
                // Titles are omitted entirely: they were drawn inside a 40dp
                // annulus and overlapped each other. The legend below carries
                // the numbers instead.
                sections: <PieChartSectionData>[
                  PieChartSectionData(
                    color: colors.protein,
                    value: proteinKcal,
                    title: '',
                    radius: 26,
                  ),
                  PieChartSectionData(
                    color: colors.carbs,
                    value: carbsKcal,
                    title: '',
                    radius: 26,
                  ),
                  PieChartSectionData(
                    color: colors.fat,
                    value: fatKcal,
                    title: '',
                    radius: 26,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: Space.lg),
          _LegendRow(
            kind: MacroKind.protein,
            kcal: proteinKcal,
            share: proteinKcal / totalKcal,
          ),
          const SizedBox(height: Space.sm),
          _LegendRow(
            kind: MacroKind.carbs,
            kcal: carbsKcal,
            share: carbsKcal / totalKcal,
          ),
          const SizedBox(height: Space.sm),
          _LegendRow(
            kind: MacroKind.fat,
            kcal: fatKcal,
            share: fatKcal / totalKcal,
          ),
        ],
      ),
    );
  }
}

class _LegendRow extends StatelessWidget {
  const _LegendRow({
    required this.kind,
    required this.kcal,
    required this.share,
  });

  final MacroKind kind;
  final double kcal;
  final double share;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    final TextTheme textTheme = context.text;

    return Row(
      children: <Widget>[
        Container(
          width: Space.md,
          height: Space.md,
          decoration: BoxDecoration(
            color: colors.macro(kind),
            borderRadius: BorderRadius.circular(Radii.sm),
          ),
        ),
        const SizedBox(width: Space.sm),
        Expanded(
          child: Text(
            kind.label,
            style: textTheme.bodyMedium?.copyWith(color: colors.textPrimary),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        Text(
          '${kcal.round()} kcal · ${(share * 100).round()}%',
          style: textTheme.bodySmall,
          maxLines: 1,
        ),
      ],
    );
  }
}

class _TargetsCard extends StatelessWidget {
  const _TargetsCard({required this.goal, required this.consumed});

  final Nutrition goal;
  final Nutrition consumed;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      elevated: true,
      child: Column(
        children: <Widget>[
          StatRow(
            label: 'Calories',
            caption: 'Daily target',
            value: '${goal.calories.round()} kcal',
          ),
          const Divider(),
          StatRow(
            label: 'Protein',
            caption: 'Daily target',
            value: '${goal.proteinG.round()} g',
          ),
          const Divider(),
          StatRow(
            label: 'Remaining today',
            caption: 'Calories left against target',
            value: '${(goal.calories - consumed.calories).round()} kcal',
          ),
        ],
      ),
    );
  }
}

/// Formats a date key as a short weekday label for the trend axis.
extension on DailyCalories {
  String get weekdayLabel => DateFormat('E').format(DateTime.parse(date));
}
