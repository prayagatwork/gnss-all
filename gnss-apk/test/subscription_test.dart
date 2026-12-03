import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:skytrack_gps_explorer/data/cloud/cloud_sync_service.dart';
import 'package:skytrack_gps_explorer/data/logging/live_txt_logger.dart';
import 'package:skytrack_gps_explorer/data/logging/track_file_repository.dart';
import 'package:skytrack_gps_explorer/domain/models/gps_fix.dart';
import 'package:skytrack_gps_explorer/features/cloud_sync_controller.dart';
import 'package:skytrack_gps_explorer/features/gps_session_controller.dart';
import 'package:skytrack_gps_explorer/features/subscription_controller.dart';

final fix = GpsFix(
    receivedAtUtc: DateTime.utc(2026, 10, 21),
    latitudeDeg: 28.6139,
    longitudeDeg: 77.2090,
    altitudeM: 216,
    speedKmh: 3,
    headingDeg: 40,
    accuracyM: 5);

class _CloudProbe extends CloudSyncService {
  bool called = false;
  @override
  Future<CloudSyncResult> syncFiles({required GpsLogStorage storage}) async {
    called = true;
    return const CloudSyncResult(uploaded: 0, isDemo: true, message: 'Demo');
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('three cumulative tiers grant only their intended capabilities', () {
    for (final entry in [
      (SubscriptionTier.none, false, false, false),
      (SubscriptionTier.tier1, true, false, false),
      (SubscriptionTier.tier2, true, true, false),
      (SubscriptionTier.tier3, true, true, true),
    ]) {
      final subscription = SubscriptionState(tier: entry.$1, isDemo: true);
      expect(subscription.canSaveData, entry.$2);
      expect(subscription.hasSnapshots, entry.$2);
      expect(subscription.hasGoogleMaps, entry.$3);
      expect(subscription.hasCloudSync, entry.$4);
    }
  });

  test('tester choice persists and can be reset to free', () async {
    final first = SubscriptionController();
    await first.selectDemoTier(SubscriptionTier.tier2);
    first.dispose();
    final restored = SubscriptionController();
    addTearDown(restored.dispose);
    await restored.ready;
    expect(restored.state.tier, SubscriptionTier.tier2);
    expect(restored.state.hasGoogleMaps, isTrue);
    expect(restored.state.hasCloudSync, isFalse);
    await restored.clear();
    expect(restored.state.canSaveData, isFalse);
  });

  test('expired subscriptions have no paid capabilities', () {
    final subscription = SubscriptionState(
        tier: SubscriptionTier.tier3, expiresAtUtc: DateTime.utc(2000));
    expect(subscription.canSaveData, isFalse);
    expect(subscription.hasGoogleMaps, isFalse);
    expect(subscription.hasCloudSync, isFalse);
  });

  test('free preview retains live points without creating a log or export',
      () async {
    final controller = GpsSessionController(canSaveData: () => false);
    addTearDown(controller.dispose);
    controller.debugSetCurrentFixForTesting(fix);
    await controller.startRecording(RecordMode.time, 60, false, 10);
    await controller.addWaypoint();
    await controller.stopRecording();
    expect(controller.state.pathPoints, hasLength(2));
    expect(controller.state.savedLogPath, isEmpty);
    expect(await controller.saveLog(), isNull);
    expect(await controller.trackExportPathForSharing(), isNull);
    expect(controller.state.satellites, isEmpty);
  });

  test('downgrading stops new saves and keeps an existing local file',
      () async {
    var canSave = true;
    final controller = GpsSessionController(canSaveData: () => canSave);
    addTearDown(controller.dispose);
    await controller.setLogStorage(GpsLogStorage.temporary);
    controller.debugSetCurrentFixForTesting(fix);
    await controller.startRecording(RecordMode.time, 60, false, 10);
    await controller.stopRecording();
    final path = controller.state.savedLogPath!;
    addTearDown(() async {
      await LiveTxtLogger.delete(path);
      await TrackFileRepository.deleteCompanionExports(path);
    });
    final before = await File(path).readAsString();
    canSave = false;
    controller.savingPermissionChanged();
    await controller.addWaypoint();
    expect(await controller.saveLog(), isNull);
    expect(await controller.trackExportPathForSharing(), isNull);
    expect(await File(path).readAsString(), before);
  });

  test('cloud backup is enforced by the controller at Tier 3', () async {
    final probe = _CloudProbe();
    final container = ProviderContainer(overrides: [
      cloudSyncProvider.overrideWith((ref) => CloudSyncController(ref, probe))
    ]);
    addTearDown(container.dispose);
    final subscription = container.read(subscriptionProvider.notifier);
    await subscription.selectDemoTier(SubscriptionTier.tier1);
    final cloud = container.read(cloudSyncProvider.notifier);
    expect(await cloud.sync(storage: GpsLogStorage.temporary), isNull);
    expect(probe.called, isFalse);
    await subscription.selectDemoTier(SubscriptionTier.tier3);
    expect(await cloud.sync(storage: GpsLogStorage.temporary), isNotNull);
    expect(probe.called, isTrue);
  });
}
