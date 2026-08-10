import 'package:flutter/material.dart';
import '../../core/theme/tokens.dart';

/// One macro's progress toward its daily target.
///
/// Label and value are stacked rather than placed in a space-between Row: three
/// of these sit in `Expanded`s on a shared row, giving each roughly 90dp on a
/// 360dp screen, while "Protein" plus "150g / 150g" needs about 104dp
/// side-by-side. The previous horizontal layout overflowed on a stock phone at
/// default text size.
class MacroBar extends StatelessWidget {
  const MacroBar({
    super.key,
    required this.kind,
    required this.consumedGrams,
    required this.targetGrams,
  });

  final MacroKind kind;
  final double consumedGrams;
  final double targetGrams;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    final TextTheme textTheme = context.text;
    final Color barColor = colors.macro(kind);

    final double fillRatio = targetGrams > 0
        ? (consumedGrams / targetGrams).clamp(0.0, 1.0)
        : 0.0;
    final bool isOver = targetGrams > 0 && consumedGrams > targetGrams;

    return Semantics(
      label: '${kind.label}: ${consumedGrams.round()} of '
          '${targetGrams.round()} grams',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                width: Space.sm,
                height: Space.sm,
                decoration: BoxDecoration(color: barColor, shape: BoxShape.circle),
              ),
              const SizedBox(width: Space.xs),
              Expanded(
                child: Text(
                  kind.label,
                  style: textTheme.labelMedium?.copyWith(
                    color: colors.textPrimary,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: Space.xs),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              '${consumedGrams.round()}g',
              style: textTheme.titleMedium?.copyWith(
                color: isOver ? colors.warning : colors.textPrimary,
              ),
              maxLines: 1,
            ),
          ),
          Text(
            'of ${targetGrams.round()}g',
            style: textTheme.bodySmall?.copyWith(color: colors.textTertiary),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: Space.sm),
          ClipRRect(
            borderRadius: BorderRadius.circular(Radii.pill),
            child: LinearProgressIndicator(
              value: fillRatio,
              minHeight: 6,
              backgroundColor: colors.border,
              valueColor: AlwaysStoppedAnimation<Color>(
                isOver ? colors.warning : barColor,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Protein / carbs / fat side by side.
class MacroSummaryRow extends StatelessWidget {
  const MacroSummaryRow({
    super.key,
    required this.proteinConsumed,
    required this.proteinTarget,
    required this.carbsConsumed,
    required this.carbsTarget,
    required this.fatConsumed,
    required this.fatTarget,
  });

  final double proteinConsumed;
  final double proteinTarget;
  final double carbsConsumed;
  final double carbsTarget;
  final double fatConsumed;
  final double fatTarget;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Expanded(
          child: MacroBar(
            kind: MacroKind.protein,
            consumedGrams: proteinConsumed,
            targetGrams: proteinTarget,
          ),
        ),
        const SizedBox(width: Space.md),
        Expanded(
          child: MacroBar(
            kind: MacroKind.carbs,
            consumedGrams: carbsConsumed,
            targetGrams: carbsTarget,
          ),
        ),
        const SizedBox(width: Space.md),
        Expanded(
          child: MacroBar(
            kind: MacroKind.fat,
            consumedGrams: fatConsumed,
            targetGrams: fatTarget,
          ),
        ),
      ],
    );
  }
}
