import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:skytrack_gps_explorer/domain/models/path_point.dart';
import 'package:skytrack_gps_explorer/features/app_theme.dart';
import 'package:skytrack_gps_explorer/features/gps_session_controller.dart';
import 'package:skytrack_gps_explorer/features/satellite_screen.dart';

class _ChartGpsController extends GpsSessionController {
  _ChartGpsController(List<PathPoint> points) {
    state = state.copyWith(
      pathPoints: points,
      totalDistance: points.length > 1 ? 1600 : 0,
    );
  }
}

void _expectVisibleLabels(WidgetTester tester, List<String> labels) {
  final chart = find
      .ancestor(
          of: find.text(labels.first), matching: find.byType(RepaintBoundary))
      .first;
  for (final label in labels) {
    final finder = find.descendant(of: chart, matching: find.text(label));
    expect(finder.hitTestable(), findsOneWidget);
    final paragraph = tester.renderObject<RenderParagraph>(finder);
    expect(paragraph.didExceedMaxLines, isFalse, reason: '$label is clipped');

    // The labels must also be included when the chart is exported as a PNG.
    final chartBounds = tester.getRect(chart);
    final labelBounds = tester.getRect(finder);
    expect(chartBounds.contains(labelBounds.deflate(0.01).topLeft), isTrue);
    expect(chartBounds.contains(labelBounds.deflate(0.01).bottomRight), isTrue);
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  for (final theme in AppThemeChoice.values) {
    for (final size in const [
      Size(320, 568),
      Size(390, 844),
      Size(844, 390),
      Size(800, 1280),
    ]) {
      for (final pointCount in [0, 1, 3]) {
        testWidgets(
            'fixed statistics at $size with $pointCount points in ${theme.name}',
            (tester) async {
          tester.view.devicePixelRatio = 1;
          tester.view.physicalSize = size;
          addTearDown(tester.view.resetDevicePixelRatio);
          addTearDown(tester.view.resetPhysicalSize);
          final points = List.generate(
            pointCount,
            (i) => PathPoint(
              timestamp: DateTime(2026, 10, 21, 12, 0, i * 30),
              latitude: 28.6 + i * 0.001,
              longitude: 77.2,
              altitude: 200.0 + i,
              speed: 10.0 + i,
              bearing: 0,
            ),
          );
          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                gpsSessionProvider
                    .overrideWith((ref) => _ChartGpsController(points)),
              ],
              child: MaterialApp(
                theme: AppTheme.build(theme),
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context).copyWith(
                    padding: const EdgeInsets.only(top: 24, bottom: 24),
                  ),
                  child: child!,
                ),
                home: Scaffold(
                  appBar: AppBar(
                    title: const Text('GNSS TrackMap'),
                    bottom: const PreferredSize(
                      preferredSize: Size.fromHeight(48),
                      child: SizedBox(height: 48),
                    ),
                  ),
                  body: const StatisticsScreen(),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(
            find.descendant(
              of: find.byType(StatisticsScreen),
              matching: find.byType(Scrollable),
            ),
            findsNothing,
          );
          for (final text in [
            'Points',
            'Track length',
            'Record duration',
            'Vertical distance',
            'KML',
            'KPZ',
            'TXT'
          ]) {
            expect(find.text(text).hitTestable(), findsOneWidget);
          }

          for (final plot in ['Speed Plot', 'Elevation Plot']) {
            await tester.tap(find.text(plot));
            await tester.pumpAndSettle();
            _expectVisibleLabels(tester, [
              'Distance (m / km)',
              '0 m',
              if (pointCount > 1) ...['800 m', '1.6 km'],
            ]);

            await tester.tap(find.text('Time'));
            await tester.pumpAndSettle();
            _expectVisibleLabels(tester, [
              'Time (local)',
              if (pointCount == 0) '--:--:--' else '12:00:00',
              if (pointCount > 1) ...['12:00:30', '12:01:00'],
            ]);

            await tester.tap(find.text('Distance'));
            await tester.pumpAndSettle();
          }
          expect(tester.takeException(), isNull);
        });
      }
    }
  }
}
