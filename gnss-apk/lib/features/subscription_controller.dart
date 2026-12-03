import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/integration_config.dart';

enum SubscriptionTier { none, tier1, tier2, tier3 }

class SubscriptionState {
  final SubscriptionTier tier;
  final DateTime? expiresAtUtc;
  final bool isDemo;

  const SubscriptionState(
      {required this.tier, this.expiresAtUtc, this.isDemo = false});
  factory SubscriptionState.initial() =>
      const SubscriptionState(tier: SubscriptionTier.none);

  bool get isActive =>
      tier != SubscriptionTier.none &&
      (!isDemo || IntegrationConfig.demoMode) &&
      (expiresAtUtc == null || expiresAtUtc!.isAfter(DateTime.now().toUtc()));
  bool get canSaveData => isActive;
  bool get hasGoogleMaps =>
      isActive && tier.index >= SubscriptionTier.tier2.index;
  bool get hasCloudSync => isActive && tier == SubscriptionTier.tier3;
  bool get hasPremiumMaps => hasGoogleMaps;
  bool get hasStatistics => canSaveData;
  bool get hasSnapshots => canSaveData;

  String get label => !isActive
      ? 'FREE'
      : switch (tier) {
          SubscriptionTier.tier1 => 'TIER 1 · Local saves',
          SubscriptionTier.tier2 => 'TIER 2 · Google Maps',
          SubscriptionTier.tier3 => 'TIER 3 · Cloud backup',
          SubscriptionTier.none => 'FREE',
        };
}

class SubscriptionController extends StateNotifier<SubscriptionState> {
  late final Future<void> ready;
  Timer? _expiration;

  SubscriptionController() : super(SubscriptionState.initial()) {
    ready = _load();
  }

  Future<void> selectDemoTier(SubscriptionTier tier) async {
    if (!IntegrationConfig.demoMode) {
      throw StateError('Tester subscriptions are disabled in this build.');
    }
    await ready;
    state =
        SubscriptionState(tier: tier, isDemo: tier != SubscriptionTier.none);
    _expiration?.cancel();
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString('subscription_tier', tier.name);
    await preferences.setBool(
        'subscription_demo', tier != SubscriptionTier.none);
    await preferences.remove('subscription_expires_at');
  }

  Future<void> clear() => selectDemoTier(SubscriptionTier.none);

  Future<void> _load() async {
    final preferences = await SharedPreferences.getInstance();
    final name = preferences.getString('subscription_tier');
    // Previous APK builds offered monthly/annual demo access to every feature.
    final legacy = name == 'monthly' || name == 'annual';
    final tier = legacy
        ? SubscriptionTier.tier3
        : SubscriptionTier.values.firstWhere(
            (tier) => tier.name == name,
            orElse: () => SubscriptionTier.none,
          );
    final expiresAt = DateTime.tryParse(
        preferences.getString('subscription_expires_at') ?? '');
    state = SubscriptionState(
        tier: tier,
        expiresAtUtc: expiresAt,
        isDemo: legacy || (preferences.getBool('subscription_demo') ?? false));
    if (expiresAt != null && state.isActive) {
      _expiration = Timer(expiresAt.difference(DateTime.now().toUtc()), () {
        if (mounted) {
          state = SubscriptionState(
              tier: state.tier,
              expiresAtUtc: state.expiresAtUtc,
              isDemo: state.isDemo);
        }
      });
    }
  }

  @override
  void dispose() {
    _expiration?.cancel();
    super.dispose();
  }
}

final subscriptionProvider =
    StateNotifierProvider<SubscriptionController, SubscriptionState>(
  (ref) => SubscriptionController(),
);
