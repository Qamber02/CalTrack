import 'package:flutter/material.dart';

import '../../core/theme/tokens.dart';

/// Height of the app's bottom navigation bar, excluding system insets.
///
/// Screens need this to reserve scroll space; the bar is drawn over the body,
/// so content that ignores it ends up underneath the tab labels.
const double kBottomBarHeight = 72;

/// Standard horizontal page gutter.
const double kPageGutter = Space.lg;

/// A sliver-based page shell with a large title and a correct bottom inset.
///
/// Every tab screen uses this instead of its own `Scaffold`. Three reasons:
/// nested Scaffolds each bring their own AppBar and background; slivers give a
/// collapsing title for free; and the bottom-inset budget is computed in exactly
/// one place rather than being forgotten per screen.
class ScreenScaffold extends StatelessWidget {
  const ScreenScaffold({
    super.key,
    required this.title,
    required this.slivers,
    this.actions,
    this.leading,
    this.subtitle,
    this.onRefresh,
    this.reserveBottomBar = true,
  });

  final String title;
  final String? subtitle;
  final Widget? leading;
  final List<Widget> slivers;
  final List<Widget>? actions;

  /// When provided, the screen supports pull-to-refresh.
  final Future<void> Function()? onRefresh;

  /// Set false for screens presented outside the tab shell (full-screen routes),
  /// which have no bottom bar to clear.
  final bool reserveBottomBar;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    final TextTheme textTheme = context.text;

    // viewPadding, not padding: `padding` is zeroed out when the keyboard is up,
    // which would collapse the reserved space mid-scroll.
    final double systemBottom = MediaQuery.viewPaddingOf(context).bottom;
    final double bottomInset =
        reserveBottomBar ? kBottomBarHeight + systemBottom + Space.lg : Space.lg;

    final Widget scrollView = CustomScrollView(
      slivers: <Widget>[
        SliverAppBar.large(
          pinned: true,
          backgroundColor: colors.bg,
          surfaceTintColor: Colors.transparent,
          actions: actions,
          expandedHeight: subtitle == null ? null : 148,
          flexibleSpace: FlexibleSpaceBar(
            titlePadding: const EdgeInsets.only(
              left: kPageGutter,
              bottom: Space.md,
              right: kPageGutter,
            ),
            title: Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: <Widget>[
                if (leading != null) ...<Widget>[
                  leading!,
                  const SizedBox(width: Space.sm),
                ],
                Flexible(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        title,
                        style: textTheme.headlineMedium,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (subtitle != null)
                        Text(
                          subtitle!,
                          style: textTheme.bodySmall,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        ...slivers,
        SliverToBoxAdapter(child: SizedBox(height: bottomInset)),
      ],
    );

    if (onRefresh == null) return scrollView;
    return RefreshIndicator(
      onRefresh: onRefresh!,
      color: colors.accent,
      backgroundColor: colors.surface,
      child: scrollView,
    );
  }
}

/// Wraps page content in the standard gutter and vertical rhythm.
///
/// Cards have `margin: EdgeInsets.zero` from the theme, so without a spacing
/// owner adjacent cards touch — which is most of the "components into each
/// other" complaint.
class SliverPageSection extends StatelessWidget {
  const SliverPageSection({
    super.key,
    required this.children,
    this.spacing = Space.md,
  });

  final List<Widget> children;
  final double spacing;

  @override
  Widget build(BuildContext context) {
    return SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: kPageGutter),
      sliver: SliverList.separated(
        itemCount: children.length,
        itemBuilder: (BuildContext context, int index) => children[index],
        separatorBuilder: (BuildContext context, int index) =>
            SizedBox(height: spacing),
      ),
    );
  }
}

/// A padded card. Clipping comes from the theme; this adds the interior padding
/// and an optional tap target so call sites stop hand-rolling both.
class AppCard extends StatelessWidget {
  const AppCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(Space.lg),
    this.onTap,
    this.elevated = false,
    this.accentBorder = false,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;

  /// Uses the raised surface tone — meaningful now that light-mode
  /// `surfaceElevated` differs from `surface`.
  final bool elevated;

  final bool accentBorder;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;

    final Widget content = Padding(padding: padding, child: child);

    return Card(
      color: elevated ? colors.surfaceElevated : colors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Radii.xl),
        side: BorderSide(
          color: accentBorder ? colors.accent : colors.border,
          width: accentBorder ? 1.5 : 1,
        ),
      ),
      child: onTap == null
          ? content
          : InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(Radii.xl),
              child: content,
            ),
    );
  }
}

/// Small tracked-out section label. Casing is applied here so headers cannot
/// drift between screens.
class SectionHeader extends StatelessWidget {
  const SectionHeader({
    super.key,
    required this.label,
    this.trailing,
  });

  final String label;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final TextTheme textTheme = context.text;

    return Padding(
      padding: const EdgeInsets.only(
        top: Space.sm,
        bottom: Space.sm,
        left: Space.xs,
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Text(
              label.toUpperCase(),
              style: textTheme.labelSmall,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

/// A label/value row that survives long labels and large text.
///
/// Replaces the `Row(spaceBetween, [Column, Text])` shape repeated across the
/// diary, scan result, editor, and onboarding screens — a Column inside a Row
/// takes its maximum intrinsic width, so that pattern always overflows.
class StatRow extends StatelessWidget {
  const StatRow({
    super.key,
    required this.label,
    required this.value,
    this.caption,
    this.valueStyle,
    this.valueColor,
  });

  final String label;
  final String value;
  final String? caption;
  final TextStyle? valueStyle;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    final TextTheme textTheme = context.text;
    final AppColors colors = context.colors;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                label,
                style: textTheme.titleMedium,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              if (caption != null) ...<Widget>[
                const SizedBox(height: Space.xxs),
                Text(
                  caption!,
                  style: textTheme.bodySmall,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ],
          ),
        ),
        const SizedBox(width: Space.md),
        // Bounded so a large numeral shrinks rather than overflowing, and never
        // takes more than half the row.
        ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: MediaQuery.sizeOf(context).width * 0.42,
          ),
          child: Text(
            value,
            style: (valueStyle ?? textTheme.titleLarge)?.copyWith(
              color: valueColor ?? colors.textPrimary,
            ),
            textAlign: TextAlign.end,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }
}

/// Compact metric tile for grids of small numbers.
class MetricTile extends StatelessWidget {
  const MetricTile({
    super.key,
    required this.label,
    required this.value,
    this.accent,
    this.icon,
  });

  final String label;
  final String value;
  final Color? accent;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final TextTheme textTheme = context.text;
    final AppColors colors = context.colors;

    return AppCard(
      padding: const EdgeInsets.all(Space.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Row(
            children: <Widget>[
              if (icon != null) ...<Widget>[
                Icon(icon, size: 16, color: accent ?? colors.textTertiary),
                const SizedBox(width: Space.xs),
              ],
              Expanded(
                child: Text(
                  label.toUpperCase(),
                  style: textTheme.labelSmall,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: Space.sm),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              style: textTheme.headlineSmall?.copyWith(color: accent),
              maxLines: 1,
            ),
          ),
        ],
      ),
    );
  }
}

/// Placeholder for a section with no data yet.
class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.message,
    this.action,
    this.compact = false,
  });

  final IconData icon;
  final String message;
  final Widget? action;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    final TextTheme textTheme = context.text;

    return Padding(
      padding: EdgeInsets.symmetric(
        vertical: compact ? Space.lg : Space.xxxl,
        horizontal: Space.lg,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(icon, size: compact ? 28 : 40, color: colors.textTertiary),
          SizedBox(height: compact ? Space.sm : Space.lg),
          Text(
            message,
            style: textTheme.bodyMedium,
            textAlign: TextAlign.center,
          ),
          if (action != null) ...<Widget>[
            const SizedBox(height: Space.lg),
            action!,
          ],
        ],
      ),
    );
  }
}

/// Persistent, non-dismissible disclaimer for AI-derived numbers.
///
/// Deliberately inline rather than a toast: the spec requires estimates to be
/// labelled as estimates everywhere they appear, and a toast disappears.
class EstimateDisclaimer extends StatelessWidget {
  const EstimateDisclaimer({super.key, this.text});

  final String? text;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    final TextTheme textTheme = context.text;

    return Container(
      padding: const EdgeInsets.all(Space.md),
      decoration: BoxDecoration(
        color: colors.warning.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(Radii.md),
        border: Border.all(color: colors.warning.withValues(alpha: 0.28)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(Icons.info_outline_rounded, size: 16, color: colors.warning),
          const SizedBox(width: Space.sm),
          Expanded(
            child: Text(
              text ??
                  'These are AI estimates, not exact measurements. Adjust '
                      'portions to match what you actually ate.',
              style: textTheme.bodySmall?.copyWith(color: colors.textSecondary),
            ),
          ),
        ],
      ),
    );
  }
}
