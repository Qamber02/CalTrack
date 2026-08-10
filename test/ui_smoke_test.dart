import 'package:caltracker/main.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('CalTrackApp smoke test renders onboarding or main shell', (WidgetTester tester) async {
    await tester.pumpWidget(
      const ProviderScope(
        child: CalTrackApp(),
      ),
    );

    // Initial pump
    await tester.pump();

    // Verify app builds without throwing exceptions
    expect(find.byType(CalTrackApp), findsOneWidget);
  });
}
