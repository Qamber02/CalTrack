import 'package:flutter/material.dart';

import '../../core/theme/tokens.dart';
import 'app_widgets.dart';

/// Bottom navigation with the scan action built in as the centre slot.
///
/// This replaces a `FloatingActionButton.extended` docked with
/// `centerDocked` onto an M3 `NavigationBar`. That combination is the app's
/// literal overlap bug: `centerDocked` expects a `BottomAppBar` with a
/// `CircularNotchedRectangle`, and `NavigationBar` has no notch — so the FAB
/// sat directly on top of two destination icons and the content above.
///
/// Making scan a real slot removes the collision structurally rather than by
/// nudging offsets, and still gives it the visual weight the spec asks for
/// (two taps from cold start to camera).
class AppBottomBar extends StatelessWidget {
  const AppBottomBar({
    super.key,
    required this.currentIndex,
    required this.onDestinationSelected,
    required this.onScanPressed,
  });

  /// Index into [destinations] — the scan button is not part of this indexing.
  final int currentIndex;
  final ValueChanged<int> onDestinationSelected;
  final VoidCallback onScanPressed;

  static const List<AppDestination> destinations = <AppDestination>[
    AppDestination(
      icon: Icons.dashboard_outlined,
      selectedIcon: Icons.dashboard_rounded,
      label: 'Today',
    ),
    AppDestination(
      icon: Icons.menu_book_outlined,
      selectedIcon: Icons.menu_book_rounded,
      label: 'Diary',
    ),
    AppDestination(
      icon: Icons.insights_outlined,
      selectedIcon: Icons.insights_rounded,
      label: 'Insights',
    ),
    AppDestination(
      icon: Icons.settings_outlined,
      selectedIcon: Icons.settings_rounded,
      label: 'Settings',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    final double systemBottom = MediaQuery.viewPaddingOf(context).bottom;

    return Container(
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border(top: BorderSide(color: colors.border)),
      ),
      padding: EdgeInsets.only(bottom: systemBottom),
      child: SizedBox(
        height: kBottomBarHeight,
        child: Row(
          children: <Widget>[
            _navItem(context, 0),
            _navItem(context, 1),
            _ScanButton(onPressed: onScanPressed),
            _navItem(context, 2),
            _navItem(context, 3),
          ],
        ),
      ),
    );
  }

  Widget _navItem(BuildContext context, int index) {
    final AppColors colors = context.colors;
    final TextTheme textTheme = context.text;
    final AppDestination destination = destinations[index];
    final bool selected = currentIndex == index;

    return Expanded(
      child: Semantics(
        button: true,
        selected: selected,
        label: destination.label,
        child: InkWell(
          onTap: () => onDestinationSelected(index),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              Icon(
                selected ? destination.selectedIcon : destination.icon,
                size: 24,
                color: selected ? colors.accent : colors.textTertiary,
              ),
              const SizedBox(height: Space.xxs),
              // Labels are short by design; ellipsis is the guard for very
              // large text scales rather than an expected state.
              Text(
                destination.label,
                style: textTheme.labelSmall?.copyWith(
                  color: selected ? colors.accent : colors.textTertiary,
                  letterSpacing: 0.2,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class AppDestination {
  const AppDestination({
    required this.icon,
    required this.selectedIcon,
    required this.label,
  });

  final IconData icon;
  final IconData selectedIcon;
  final String label;
}

/// The centre scan action. Sized to sit inside the bar's own height so nothing
/// overhangs into the content above or the labels beside it.
class _ScanButton extends StatelessWidget {
  const _ScanButton({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Space.xs),
      child: Semantics(
        button: true,
        label: 'Scan a meal with AI',
        child: Tooltip(
          message: 'Scan a meal',
          child: Material(
            color: colors.accent,
            borderRadius: BorderRadius.circular(Radii.lg),
            child: InkWell(
              onTap: onPressed,
              borderRadius: BorderRadius.circular(Radii.lg),
              child: SizedBox(
                width: 60,
                height: kMinTapTarget,
                child: Icon(
                  Icons.camera_alt_rounded,
                  color: colors.onAccent,
                  size: 26,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
