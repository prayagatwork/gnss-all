import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:skytrack_gps_explorer/main.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('App loads and shows dashboard test',
      (WidgetTester tester) async {
    // 1. Build our app and trigger a frame.
    // Since we use Riverpod, we MUST wrap GnssTrackMapApp in a ProviderScope here.
    await tester.pumpWidget(
      const ProviderScope(
        child: GnssTrackMapApp(),
      ),
    );
    await tester.pump();

    // 2. Verify that the tab shell is displayed correctly.
    expect(find.text('DASHBOARD'), findsOneWidget);
    expect(find.text('SATELLITES'), findsOneWidget);
    expect(find.text('STATISTICS'), findsOneWidget);

    // 3. Verify that the Dashboard cards are present.
    // We check for 'Latitude' because it is a core part of your updated UI.
    expect(find.text('Latitude'), findsOneWidget);
    expect(find.text('Longitude'), findsOneWidget);

    // 4. Verify that the Action Buttons are present.
    expect(find.text('Start Path'), findsOneWidget);
    expect(find.text('Share Location'), findsOneWidget);
    expect(find.text('Add Waypoint'), findsOneWidget);

    expect(find.text('Select GNSS Device'), findsNothing);
    expect(
      tester.getTopLeft(find.text('Path')).dy,
      lessThan(tester.getTopLeft(find.text('Start Path')).dy),
    );
  });

  testWidgets('Windows exe shows the same GPS dashboard',
      (WidgetTester tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    try {
      await tester.pumpWidget(
        const ProviderScope(
          child: GnssTrackMapApp(),
        ),
      );
      await tester.pump();

      expect(find.text('Latitude'), findsOneWidget);
      expect(find.text('SATELLITES'), findsOneWidget);
      expect(find.text('STATISTICS'), findsOneWidget);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
}
