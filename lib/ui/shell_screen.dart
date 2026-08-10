import 'package:flutter/material.dart';

import '../core/theme/tokens.dart';
import 'assistant/assistant_screen.dart';
import 'dashboard/dashboard_screen.dart';
import 'diary/diary_screen.dart';
import 'insights/insights_screen.dart';
import 'scanner/scanner_screen.dart';
import 'settings/settings_screen.dart';
import 'widgets/app_bottom_bar.dart';

/// The tab shell.
///
/// Owns the app's only `Scaffold` for tabbed content — each screen contributes
/// slivers instead of nesting its own Scaffold and AppBar, which previously kept
/// four AppBars alive simultaneously inside an IndexedStack.
class ShellScreen extends StatefulWidget {
  const ShellScreen({super.key});

  @override
  State<ShellScreen> createState() => _ShellScreenState();
}

class _ShellScreenState extends State<ShellScreen> {
  int _currentIndex = 0;

  /// Tabs the user has actually opened.
  ///
  /// `IndexedStack` builds every child eagerly, which meant Settings — and its
  /// model-listing network probe — ran at app launch before the user had been
  /// anywhere near it. Unvisited tabs stay as cheap placeholders; visited ones
  /// keep their state for the rest of the session.
  final Set<int> _visited = <int>{0};

  static const int _settingsTabIndex = 3;

  void _openScanner() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => ScannerScreen(
          onOpenSettings: () => _goToTab(_settingsTabIndex),
        ),
        fullscreenDialog: true,
      ),
    );
  }

  void _openAssistant() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => const AssistantScreen(),
      ),
    );
  }

  /// Switches tabs. Passed to screens that deep-link into another tab (e.g. an
  /// error state offering "Open Settings"), replacing a
  /// `DefaultTabController.of(context)` call that threw — no TabController has
  /// ever existed in this app.
  void _goToTab(int index) {
    if (!mounted) return;
    setState(() {
      _currentIndex = index;
      _visited.add(index);
    });
  }

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;

    final List<Widget> pages = <Widget>[
      DashboardScreen(
        onOpenScanner: _openScanner,
        onOpenAssistant: _openAssistant,
        onNavigateToTab: _goToTab,
      ),
      const DiaryScreen(),
      const InsightsScreen(),
      const SettingsScreen(),
    ];

    return Scaffold(
      backgroundColor: colors.bg,
      body: IndexedStack(
        index: _currentIndex,
        children: <Widget>[
          for (int i = 0; i < pages.length; i++)
            if (_visited.contains(i)) pages[i] else const SizedBox.shrink(),
        ],
      ),
      bottomNavigationBar: AppBottomBar(
        currentIndex: _currentIndex,
        onDestinationSelected: _goToTab,
        onScanPressed: _openScanner,
      ),
    );
  }
}
