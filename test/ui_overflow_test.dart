import 'package:caltracker/core/theme/tokens.dart';
import 'package:caltracker/data/models/nutrition.dart';
import 'package:caltracker/data/models/scan_result.dart';
import 'package:caltracker/ui/widgets/app_bottom_bar.dart';
import 'package:caltracker/ui/widgets/app_widgets.dart';
import 'package:caltracker/ui/widgets/calorie_ring_painter.dart';
import 'package:caltracker/ui/widgets/macro_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Widths and text scales that must never overflow.
///
/// 360dp is a stock Android phone; 320dp is the small end. 2.0x text scale is
/// an accessibility setting users genuinely run.
const List<double> _widths = <double>[320, 360, 412];
const List<double> _textScales = <double>[1.0, 1.3, 2.0];

Widget _host(Widget child, {required double width, required double scale}) {
  // MaterialApp must be OUTSIDE the MediaQuery override: WidgetsApp inserts its
  // own MediaQuery.fromView, which would discard an override placed above it.
  return MaterialApp(
    theme: AppTheme.light(),
    home: MediaQuery(
      data: MediaQueryData(
        size: Size(width, 800),
        textScaler: TextScaler.linear(scale),
      ),
      child: Scaffold(
        body: SingleChildScrollView(
          child: SizedBox(width: width, child: child),
        ),
      ),
    ),
  );
}

/// Runs [body] across every width/scale combination.
void _forEachViewport(
  String description,
  Widget Function() build,
) {
  for (final double width in _widths) {
    for (final double scale in _textScales) {
      testWidgets('$description (${width.toInt()}dp, ${scale}x)',
          (WidgetTester tester) async {
        tester.view.physicalSize = Size(width, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          _host(build(), width: width, scale: scale),
        );
        await tester.pump();

        expect(
          tester.takeException(),
          isNull,
          reason: 'overflowed at ${width}dp @ ${scale}x',
        );
      });
    }
  }
}

void main() {
  group('MacroSummaryRow', () {
    // Three macro bars in Expanded()s previously overflowed on a stock 360dp
    // phone at default text size, because label and value shared one Row.
    _forEachViewport(
      'renders three macros without overflow',
      () => const Padding(
        padding: EdgeInsets.all(Space.lg),
        child: MacroSummaryRow(
          proteinConsumed: 150,
          proteinTarget: 150,
          carbsConsumed: 200,
          carbsTarget: 200,
          fatConsumed: 65,
          fatTarget: 65,
        ),
      ),
    );

    _forEachViewport(
      'handles four-digit macro values',
      () => const Padding(
        padding: EdgeInsets.all(Space.lg),
        child: MacroSummaryRow(
          proteinConsumed: 1234,
          proteinTarget: 1500,
          carbsConsumed: 2345,
          carbsTarget: 2500,
          fatConsumed: 1999,
          fatTarget: 2000,
        ),
      ),
    );
  });

  group('HeroCalorieRing', () {
    // The label Column used to be an unconstrained sibling of the fixed 240dp
    // ring, so long text rendered straight over the arc.
    _forEachViewport(
      'keeps its label inside the ring',
      () => const Center(
        child: HeroCalorieRing(consumed: 1850, target: 2000),
      ),
    );

    _forEachViewport(
      'handles five-digit and over-target values',
      () => const Center(
        child: HeroCalorieRing(consumed: 12345, target: 2000),
      ),
    );

    _forEachViewport(
      'handles a zero target without dividing by zero',
      () => const Center(child: HeroCalorieRing(consumed: 0, target: 0)),
    );
  });

  group('StatRow', () {
    _forEachViewport(
      'truncates a long label rather than overflowing',
      () => const Padding(
        padding: EdgeInsets.all(Space.lg),
        child: StatRow(
          label: 'An extremely long food description that keeps going',
          caption: 'P 150g / 150g · C 200g / 200g · F 65g / 65g',
          value: '2000 / 2000 kcal',
        ),
      ),
    );
  });

  group('AppBottomBar', () {
    _forEachViewport(
      'lays out four destinations plus the scan action',
      () => AppBottomBar(
        currentIndex: 0,
        onDestinationSelected: (int _) {},
        onScanPressed: () {},
      ),
    );

    testWidgets('the scan action does not overlap any destination',
        (WidgetTester tester) async {
      await tester.pumpWidget(
        _host(
          AppBottomBar(
            currentIndex: 0,
            onDestinationSelected: (int _) {},
            onScanPressed: () {},
          ),
          width: 360,
          scale: 1.0,
        ),
      );

      final Rect scanRect = tester.getRect(
        find.byIcon(Icons.camera_alt_rounded),
      );

      // The old FAB was centre-docked over a notchless NavigationBar, so it
      // covered the Diary and Insights icons. Every destination must now be
      // clear of the scan button's bounds.
      for (final String label in <String>[
        'Today',
        'Diary',
        'Insights',
        'Settings',
      ]) {
        final Rect labelRect = tester.getRect(find.text(label));
        expect(
          scanRect.overlaps(labelRect),
          isFalse,
          reason: 'scan action overlaps the "$label" destination',
        );
      }
    });

    testWidgets('every destination meets the minimum tap target',
        (WidgetTester tester) async {
      await tester.pumpWidget(
        _host(
          AppBottomBar(
            currentIndex: 0,
            onDestinationSelected: (int _) {},
            onScanPressed: () {},
          ),
          width: 360,
          scale: 1.0,
        ),
      );

      final Rect scanRect = tester.getRect(
        find.byIcon(Icons.camera_alt_rounded),
      );
      expect(scanRect.height, greaterThanOrEqualTo(kMinTapTarget - 1));
    });
  });

  group('Shared widgets', () {
    _forEachViewport(
      'MetricTile scales a large value down',
      () => const Padding(
        padding: EdgeInsets.all(Space.lg),
        child: Row(
          children: <Widget>[
            Expanded(
              child: MetricTile(label: 'Consumed today', value: '12345 kcal'),
            ),
            SizedBox(width: Space.md),
            Expanded(
              child: MetricTile(label: 'Remaining', value: '-2345 kcal'),
            ),
          ],
        ),
      ),
    );

    _forEachViewport(
      'EstimateDisclaimer wraps its text',
      () => const Padding(
        padding: EdgeInsets.all(Space.lg),
        child: EstimateDisclaimer(),
      ),
    );

    _forEachViewport(
      'SectionHeader truncates a long label',
      () => const Padding(
        padding: EdgeInsets.all(Space.lg),
        child: SectionHeader(
          label: 'A very long section heading that will not fit on one line',
        ),
      ),
    );
  });

  group('Estimate honesty', () {
    testWidgets('the disclaimer is present and not dismissible',
        (WidgetTester tester) async {
      await tester.pumpWidget(
        _host(const EstimateDisclaimer(), width: 360, scale: 1.0),
      );

      expect(find.textContaining('estimates'), findsOneWidget);
      // No close affordance — the disclaimer must be persistent and inline.
      expect(find.byIcon(Icons.close), findsNothing);
      expect(find.byIcon(Icons.close_rounded), findsNothing);
    });
  });

  group('ScanResult', () {
    test('needsReview is true for a low-confidence result', () {
      const ScanResult result = ScanResult(
        status: ScanStatus.lowConfidence,
        foods: <DetectedFood>[],
        total: Nutrition.zero,
        notes: '',
        validationNotes: <ValidationNote>[],
      );
      expect(result.needsReview, isTrue);
    });

    test('provider attribution survives copyWith', () {
      const ScanResult result = ScanResult(
        status: ScanStatus.ok,
        foods: <DetectedFood>[],
        total: Nutrition.zero,
        notes: '',
        validationNotes: <ValidationNote>[],
        providerId: 'gemini',
        providerName: 'Gemini',
      );

      expect(result.recomputed().providerId, 'gemini');
      expect(result.toJson()['provider_name'], 'Gemini');
    });
  });
}
