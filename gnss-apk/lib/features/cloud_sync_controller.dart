import 'dart:async';

import '../core/integration_config.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/cloud/cloud_sync_service.dart';
import '../data/logging/live_txt_logger.dart';
import 'gps_session_controller.dart';
import 'subscription_controller.dart';

class CloudSyncController extends StateNotifier<CloudSyncState> {
  final Ref _ref;
  final CloudSyncService _service;
  Timer? _timer;

  CloudSyncController(this._ref, this._service)
      : super(CloudSyncState.initial()) {
    _timer = Timer.periodic(const Duration(hours: 1), (_) {
      unawaited(sync(
          storage: _ref.read(gpsSessionProvider).logStorage, automatic: true));
    });
  }

  Future<CloudSyncResult?> sync({
    required GpsLogStorage storage,
    bool automatic = false,
  }) async {
    final subscription = _ref.read(subscriptionProvider);
    if (!subscription.hasCloudSync) {
      if (!automatic) {
        state = state.copyWith(
          message: 'Cloud backup requires Tier 3.',
        );
      }
      return null;
    }
    if (state.isSyncing) return null;

    state = state.copyWith(
        isSyncing: true,
        message: IntegrationConfig.hasCloudBackend
            ? 'Backing up to cloud storage…'
            : 'Creating a demo backup on this device…');
    try {
      final gpsController = _ref.read(gpsSessionProvider.notifier);
      await gpsController.prepareForCloudSync();
      final result = await _service.syncFiles(storage: storage);
      state = state.copyWith(
        isSyncing: false,
        lastSyncedAtUtc: DateTime.now().toUtc(),
        message: result.message,
      );
      return result;
    } catch (error) {
      state = state.copyWith(
        isSyncing: false,
        message: 'Cloud sync failed: $error',
      );
      if (!automatic) rethrow;
      return null;
    }
  }

  Future<List<CloudBackupEntry>> listDemoBackups() =>
      _service.listDemoBackups();

  @override
  void dispose() {
    _timer?.cancel();
    _service.close();
    super.dispose();
  }
}

class CloudSyncState {
  final bool isSyncing;
  final DateTime? lastSyncedAtUtc;
  final String message;

  const CloudSyncState({
    required this.isSyncing,
    required this.lastSyncedAtUtc,
    required this.message,
  });

  factory CloudSyncState.initial() => const CloudSyncState(
        isSyncing: false,
        lastSyncedAtUtc: null,
        message: 'Cloud sync has not run yet.',
      );

  CloudSyncState copyWith({
    bool? isSyncing,
    DateTime? lastSyncedAtUtc,
    String? message,
  }) {
    return CloudSyncState(
      isSyncing: isSyncing ?? this.isSyncing,
      lastSyncedAtUtc: lastSyncedAtUtc ?? this.lastSyncedAtUtc,
      message: message ?? this.message,
    );
  }
}

final cloudSyncProvider =
    StateNotifierProvider<CloudSyncController, CloudSyncState>(
  (ref) => CloudSyncController(ref, CloudSyncService()),
);
