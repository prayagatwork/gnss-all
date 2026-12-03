import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/integration_config.dart';
import 'subscription_controller.dart';

class SubscriptionScreen extends StatelessWidget {
  const SubscriptionScreen({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Subscriptions')),
        body: const SubscriptionPanel(),
      );
}

class SubscriptionPanel extends ConsumerWidget {
  const SubscriptionPanel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final subscription = ref.watch(subscriptionProvider);
    final colors = Theme.of(context).colorScheme;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(subscription.label,
            style: Theme.of(context).textTheme.headlineSmall),
        const SizedBox(height: 8),
        const Text(
            'Live GNSS location and receiver satellites are available in free mode. Saving requires Tier 1 or higher.'),
        const SizedBox(height: 16),
        if (IntegrationConfig.demoMode) ...[
          const Divider(height: 32),
          Text('Tester controls · demo only',
              style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          const Text(
              'Switch plans to test feature access. No payment is collected. The choice is saved on this device.'),
          const SizedBox(height: 12),
          DropdownButtonFormField<SubscriptionTier>(
            key: ValueKey(subscription.tier),
            isExpanded: true,
            initialValue: subscription.isActive
                ? subscription.tier
                : SubscriptionTier.none,
            decoration: const InputDecoration(
                labelText: 'Test subscription tier',
                border: OutlineInputBorder()),
            items: const [
              DropdownMenuItem(
                  value: SubscriptionTier.none,
                  child: Text('Free · no data saving')),
              DropdownMenuItem(
                  value: SubscriptionTier.tier1,
                  child: Text('Tier 1 · local saves')),
              DropdownMenuItem(
                  value: SubscriptionTier.tier2,
                  child: Text('Tier 2 · Google Maps')),
              DropdownMenuItem(
                  value: SubscriptionTier.tier3,
                  child: Text('Tier 3 · cloud backup')),
            ],
            onChanged: (tier) async {
              if (tier == null) return;
              await ref
                  .read(subscriptionProvider.notifier)
                  .selectDemoTier(tier);
            },
          ),
        ],
        const SizedBox(height: 16),
        for (final plan in const [
          (
            SubscriptionTier.tier1,
            'Tier 1',
            'Save locally',
            'Save waypoints, TXT/CSV logs, KML/KPZ tracks and geotagged photos. Includes statistics.'
          ),
          (
            SubscriptionTier.tier2,
            'Tier 2',
            'Google Maps',
            'Everything in Tier 1, plus Google road and satellite maps. A labeled route preview is used until a Maps key is configured.'
          ),
          (
            SubscriptionTier.tier3,
            'Tier 3',
            'Cloud backup',
            'Everything in Tier 2, plus manual and hourly backup. Demo backups are stored on this device and keep the original files.'
          ),
        ])
          Card(
            margin: const EdgeInsets.only(bottom: 12),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('${plan.$2} · ${plan.$3}',
                        style: Theme.of(context).textTheme.titleMedium),
                    const SizedBox(height: 8),
                    Text(plan.$4),
                    if (subscription.isActive && subscription.tier == plan.$1)
                      Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Text(
                              'ACTIVE${subscription.isDemo ? ' · DEMO' : ''}',
                              style: TextStyle(
                                  color: colors.primary,
                                  fontWeight: FontWeight.bold))),
                  ]),
            ),
          ),
        const SizedBox(height: 20),
        const ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Icon(Icons.payments_outlined),
          title: Text('Razorpay payments · coming later'),
          subtitle: Text(
              'Checkout will be enabled after payment keys and server verification are configured. Demo tier selection does not create a paid subscription.'),
        ),
      ],
    );
  }
}
