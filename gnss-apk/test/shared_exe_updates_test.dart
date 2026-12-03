import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:skytrack_gps_explorer/data/location/external_gnss_receiver.dart';
import 'package:skytrack_gps_explorer/data/logging/live_txt_logger.dart';
import 'package:skytrack_gps_explorer/data/logging/track_file_repository.dart';
import 'package:skytrack_gps_explorer/domain/models/gps_fix.dart';
import 'package:skytrack_gps_explorer/features/app_theme.dart';
import 'package:skytrack_gps_explorer/features/gps_session_controller.dart';
import 'package:skytrack_gps_explorer/features/subscription_controller.dart';
import 'package:skytrack_gps_explorer/features/subscription_screen.dart';
import 'package:skytrack_gps_explorer/features/recording_dialogs.dart';
import 'package:skytrack_gps_explorer/main.dart';

class _TestGpsController extends GpsSessionController {
  @override
  Future<void> initializeGps() async {}

  @override
  List<ExternalSerialPortInfo> externalPorts() => const [];
}

Widget _app() => ProviderScope(
      overrides: [
        gpsSessionProvider.overrideWith((ref) => _TestGpsController())
      ],
      child: const GnssTrackMapApp(),
    );

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  for (final size in const [
    Size(320, 568),
    Size(390, 844),
    Size(844, 390),
    Size(800, 1280),
  ]) {
    testWidgets('dashboard fits ${size.width} x ${size.height}',
        (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(_app());
      await tester.pump();

      expect(find.text('DASHBOARD'), findsOneWidget);
      expect(find.text('SATELLITES'), findsOneWidget);
      expect(find.text('STATISTICS'), findsOneWidget);
      expect(find.text('Last Update'), findsOneWidget);
      expect(find.text('Avg Speed'), findsOneWidget);
      await tester.ensureVisible(find.text('Start Path'));
      expect(find.text('Start Path').hitTestable(), findsOneWidget);
      await tester.ensureVisible(find.text('Details'));
      await tester.tap(find.text('Details'));
      await tester.pumpAndSettle();
      expect(find.text('GPS not started'), findsOneWidget);

      await tester.tap(find.text('SATELLITES'));
      await tester.pumpAndSettle();
      expect(find.text('Skyplot'), findsOneWidget);
      await tester.tap(find.text('STATISTICS'));
      await tester.pumpAndSettle();
      expect(find.text('Statistics locked'), findsOneWidget);
    });
  }

  testWidgets('appearance selector and dashboard follow theme changes',
      (tester) async {
    await tester.pumpWidget(_app());
    await tester.pump();
    await tester.tap(find.byType(PopupMenuButton<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Display settings'));
    await tester.pumpAndSettle();

    for (final choice in [
      AppThemeChoice.blueBlackWhite,
      AppThemeChoice.redWhite,
      AppThemeChoice.blueBlackWhite,
    ]) {
      final label =
          choice == AppThemeChoice.redWhite ? 'Red & White' : 'Blue & Black';
      await tester.ensureVisible(find.text(label));
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
      final selector = tester.widget<SegmentedButton<AppThemeChoice>>(
        find.byType(SegmentedButton<AppThemeChoice>),
      );
      expect(selector.selected, {choice});
      expect(
        Theme.of(tester.element(find.text(label))).brightness,
        choice == AppThemeChoice.redWhite ? Brightness.light : Brightness.dark,
      );
    }

    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    final context = tester.element(find.text('Latitude'));
    final colors = Theme.of(context).colorScheme;
    final card = tester.widget<Card>(
      find
          .ancestor(of: find.text('Latitude'), matching: find.byType(Card))
          .first,
    );
    expect(card.color, colors.surfaceContainerHighest);
  });

  testWidgets('tester switches the three tiers through the subscription screen',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 700);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(_app());
    await tester.pump();
    expect(find.text('GNSS TrackMap Access'), findsNothing);

    for (final entry in [
      (SubscriptionTier.tier1, 'Tier 1 · local saves'),
      (SubscriptionTier.tier2, 'Tier 2 · Google Maps'),
      (SubscriptionTier.tier3, 'Tier 3 · cloud backup'),
    ]) {
      await tester.tap(find.byType(PopupMenuButton<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Subscriptions'));
      await tester.pumpAndSettle();
      final selector = find.byType(DropdownButtonFormField<SubscriptionTier>);
      await tester.scrollUntilVisible(selector, 250,
          scrollable: find.byType(Scrollable).last);
      await tester.tap(selector);
      await tester.pumpAndSettle();
      await tester.tap(find.text(entry.$2).last);
      await tester.pumpAndSettle();
      final container = ProviderScope.containerOf(
          tester.element(find.byType(SubscriptionPanel)));
      expect(container.read(subscriptionProvider).tier, entry.$1);
      await tester.pageBack();
      await tester.pumpAndSettle();
      if (entry.$1.index >= SubscriptionTier.tier2.index) {
        expect(
            find.text('Google Maps demo · route preview only'), findsOneWidget);
      }
    }
    await tester.ensureVisible(find.text('Start Path'));
    await tester.tap(find.text('Start Path'));
    await tester.pumpAndSettle();
    expect(find.byType(StartPathDialog), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('STATISTICS'));
    await tester.pumpAndSettle();
    expect(find.text('Statistics locked'), findsNothing);
    expect(find.text('Speed Plot'), findsOneWidget);
  });

  testWidgets('finishing a saved path resets the session and keeps its files',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 568);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final controller = await tester.runAsync(() async {
      final controller = _TestGpsController();
      await controller.setLogStorage(GpsLogStorage.temporary);
      controller.debugSetCurrentFixForTesting(
        GpsFix(
          receivedAtUtc: DateTime.now().toUtc(),
          latitudeDeg: 28.6139,
          longitudeDeg: 77.2090,
          altitudeM: 216.4,
          speedKmh: 3,
          headingDeg: 143.2,
          accuracyM: 5,
        ),
      );
      await controller.startRecording(RecordMode.time, 60, false, 10);
      await controller.trackExportPathForSharing(extension: 'txt');
      return controller;
    });
    final savedPath = controller!.state.savedLogPath!;
    addTearDown(() async {
      await LiveTxtLogger.delete(savedPath);
      await TrackFileRepository.deleteCompanionExports(savedPath);
    });

    await tester.pumpWidget(
      ProviderScope(
        overrides: [gpsSessionProvider.overrideWith((ref) => controller)],
        child: const GnssTrackMapApp(),
      ),
    );
    await tester.pump();
    await tester.ensureVisible(find.text('Finish Path'));
    await tester.runAsync(() async {
      await tester.tap(find.text('Finish Path'));
      await Future<void>(() {});
    });
    await tester.pumpAndSettle();

    expect(controller.state.pathPoints, isNotEmpty);
    expect(controller.state.logLocked, isTrue);
    expect(find.text('Done'), findsOneWidget);
    expect(controller.state.logLocked, isTrue);
    await tester.runAsync(() async {
      await tester.tap(find.text('Done'));
      await Future<void>(() {});
    });
    await tester.pumpAndSettle();

    expect(controller.state.pathPoints, isEmpty);
    expect(controller.state.savedLogPath, isEmpty);
    expect(controller.state.logLocked, isFalse);
    expect(controller.state.isRecording, isFalse);
    expect(controller.state.totalDistance, 0);
    expect(controller.state.totalDuration, Duration.zero);
    await tester.runAsync(() async {
      expect(await File(savedPath).exists(), isTrue);
      final basename = savedPath.replaceFirst(RegExp(r'\.[^.]+$'), '');
      expect(await File('$basename.kml').exists(), isTrue);
      expect(await File('$basename.kpz').exists(), isTrue);
    });
  });
}
