import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skytrack_gps_explorer/domain/models/gps_fix.dart';
import 'package:skytrack_gps_explorer/features/my_location_dialog.dart';

void main() {
  testWidgets('My Location shows GPS and projected coordinates',
      (tester) async {
    final fix = GpsFix(
      receivedAtUtc: DateTime.utc(2026, 9, 20, 10, 59, 26),
      latitudeDeg: 28.340754,
      longitudeDeg: 79.403243,
      altitudeM: 107.14,
      speedKmh: 12.5,
      headingDeg: 44,
      accuracyM: 9.94,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showMyLocationDialog(context, fix),
            child: const Text('Open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pump();

    expect(find.text('My Location'), findsOneWidget);
    expect(find.text('Altitude MSL'), findsOneWidget);
    expect(find.text('Elevation'), findsOneWidget);
    expect(find.text('Speed'), findsOneWidget);
    expect(find.text('Bearing'), findsOneWidget);
    expect(find.text('44 R'), findsOneWidget);
    expect(find.text('View with Maps'), findsOneWidget);
    expect(find.text('Share'), findsOneWidget);
  });
}
