import 'package:flutter/material.dart';

import '../../core/theme/tokens.dart';
import '../../data/models/scan_result.dart';
import '../widgets/app_widgets.dart';

/// Confidence dot: filled / half / hollow.
class ConfidenceIndicator extends StatelessWidget {
  const ConfidenceIndicator({super.key, required this.confidence});

  final double confidence;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;

    final IconData icon = switch (confidence) {
      >= 0.8 => Icons.circle_rounded,
      >= 0.45 => Icons.change_history_rounded,
      _ => Icons.panorama_fish_eye_rounded,
    };

    final Color color = switch (confidence) {
      >= 0.8 => colors.success,
      >= 0.45 => colors.warning,
      _ => colors.danger,
    };

    return Tooltip(
      message: 'Confidence: ${(confidence * 100).round()}%',
      child: Semantics(
        label: 'Confidence ${(confidence * 100).round()} percent',
        child: Icon(icon, color: color, size: 16),
      ),
    );
  }
}

class ScanResultCard extends StatelessWidget {
  const ScanResultCard({
    super.key,
    required this.result,
    required this.onAddToDiary,
    required this.onEditResults,
  });

  final ScanResult result;
  final VoidCallback onAddToDiary;
  final VoidCallback onEditResults;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    final TextTheme textTheme = context.text;

    return SafeArea(
      child: Column(
        children: <Widget>[
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(Space.lg),
              children: <Widget>[
                _HeaderCard(result: result),
                const SizedBox(height: Space.md),

                if (result.clarifyingQuestion?.isNotEmpty ?? false) ...<Widget>[
                  AppCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Row(
                          children: <Widget>[
                            Icon(
                              Icons.help_outline_rounded,
                              color: colors.warning,
                              size: 20,
                            ),
                            const SizedBox(width: Space.sm),
                            Expanded(
                              child: Text(
                                'More detail needed',
                                style: textTheme.titleMedium
                                    ?.copyWith(color: colors.warning),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: Space.xs),
                        Text(
                          result.clarifyingQuestion!,
                          style: textTheme.bodyMedium,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: Space.md),
                ],

                // Validation corrections are surfaced, never applied silently —
                // quietly rewriting a health number is dishonest.
                if (result.validationNotes.isNotEmpty) ...<Widget>[
                  AppCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          'ADJUSTED FOR PLAUSIBILITY',
                          style: textTheme.labelSmall
                              ?.copyWith(color: colors.accent),
                        ),
                        const SizedBox(height: Space.xs),
                        for (final ValidationNote note in result.validationNotes)
                          Padding(
                            padding: const EdgeInsets.only(top: Space.xxs),
                            child: Text(
                              '• $note',
                              style: textTheme.bodySmall
                                  ?.copyWith(color: colors.textPrimary),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: Space.md),
                ],

                const SectionHeader(label: 'Detected foods'),
                AppCard(
                  padding: EdgeInsets.zero,
                  child: result.foods.isEmpty
                      ? const EmptyState(
                          icon: Icons.no_food_rounded,
                          message: 'No foods could be identified.',
                          compact: true,
                        )
                      : Column(
                          children: <Widget>[
                            for (int i = 0; i < result.foods.length; i++) ...<Widget>[
                              if (i > 0)
                                Divider(
                                  height: 1,
                                  color: colors.border,
                                  indent: Space.lg,
                                  endIndent: Space.lg,
                                ),
                              _FoodRow(food: result.foods[i]),
                            ],
                          ],
                        ),
                ),
                const SizedBox(height: Space.md),

                AppCard(
                  elevated: true,
                  child: StatRow(
                    label: 'Estimated total',
                    caption: 'P ${result.total.proteinG.round()}g · '
                        'C ${result.total.carbsG.round()}g · '
                        'F ${result.total.fatG.round()}g',
                    value: '${result.total.calories.round()} kcal',
                    valueStyle: textTheme.headlineSmall,
                    valueColor: colors.accent,
                  ),
                ),
                const SizedBox(height: Space.md),
                const EstimateDisclaimer(),
              ],
            ),
          ),

          // Actions pinned outside the scroll view so they stay reachable
          // regardless of how many items were detected.
          Container(
            padding: const EdgeInsets.all(Space.lg),
            decoration: BoxDecoration(
              color: colors.surface,
              border: Border(top: BorderSide(color: colors.border)),
            ),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: onEditResults,
                    icon: const Icon(Icons.tune_rounded, size: 18),
                    label: const Text('Edit'),
                  ),
                ),
                const SizedBox(width: Space.md),
                Expanded(
                  flex: 2,
                  child: FilledButton.icon(
                    onPressed: onAddToDiary,
                    icon: const Icon(Icons.add_task_rounded, size: 18),
                    label: const Text('Add to diary'),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _HeaderCard extends StatelessWidget {
  const _HeaderCard({required this.result});

  final ScanResult result;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    final TextTheme textTheme = context.text;

    return AppCard(
      elevated: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(Icons.auto_awesome_rounded, color: colors.accent, size: 20),
              const SizedBox(width: Space.sm),
              Expanded(
                child: Text(
                  'AI meal analysis',
                  style: textTheme.titleMedium,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (result.needsReview)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: Space.sm,
                    vertical: Space.xxs,
                  ),
                  decoration: BoxDecoration(
                    color: colors.warning.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(Radii.pill),
                  ),
                  child: Text(
                    'Review',
                    style:
                        textTheme.labelSmall?.copyWith(color: colors.warning),
                  ),
                ),
            ],
          ),
          // Names the provider that actually answered — with a fallback chain
          // that is not necessarily the one the user selected.
          if (result.providerName != null || result.modelId != null) ...<Widget>[
            const SizedBox(height: Space.xs),
            Text(
              <String>[
                if (result.providerName != null) result.providerName!,
                if (result.modelId != null) result.modelId!,
              ].join(' · '),
              style: textTheme.bodySmall?.copyWith(color: colors.textTertiary),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
          if (result.isFallback) ...<Widget>[
            const SizedBox(height: Space.xs),
            Row(
              children: <Widget>[
                Icon(Icons.alt_route_rounded, size: 14, color: colors.warning),
                const SizedBox(width: Space.xs),
                Expanded(
                  child: Text(
                    result.fallbackReason ??
                        'Fell back to ${result.providerName ?? "secondary provider"}',
                    style: textTheme.bodySmall?.copyWith(color: colors.warning),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ],
          if (result.notes.isNotEmpty) ...<Widget>[
            const SizedBox(height: Space.sm),
            Text(
              result.notes,
              style: textTheme.bodyMedium?.copyWith(
                fontStyle: FontStyle.italic,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _FoodRow extends StatelessWidget {
  const _FoodRow({required this.food});

  final DetectedFood food;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    final TextTheme textTheme = context.text;
    final bool isLowConfidence =
        food.confidence < ScanResult.kLowConfidenceThreshold;

    return Container(
      // Low-confidence rows are visually distinct rather than hidden.
      color: isLowConfidence ? colors.warning.withValues(alpha: 0.06) : null,
      padding: const EdgeInsets.symmetric(
        horizontal: Space.lg,
        vertical: Space.md,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.only(top: Space.xxs),
            child: ConfidenceIndicator(confidence: food.confidence),
          ),
          const SizedBox(width: Space.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  food.name,
                  style: textTheme.titleMedium,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: Space.xxs),
                Text(
                  food.servingDescription != null
                      ? '${food.servingDescription} · ${food.estimatedGrams.round()}g'
                      : '${food.estimatedGrams.round()}g',
                  style: textTheme.bodySmall,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          const SizedBox(width: Space.md),
          Text(
            '${food.nutrition.calories.round()} kcal',
            style: textTheme.labelLarge?.copyWith(
              fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
            ),
            maxLines: 1,
          ),
        ],
      ),
    );
  }
}
