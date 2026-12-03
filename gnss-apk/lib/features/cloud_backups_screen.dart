import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/cloud/cloud_sync_service.dart';
import 'cloud_sync_controller.dart';
import 'subscription_controller.dart';

class CloudBackupsScreen extends ConsumerWidget {
  const CloudBackupsScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
        appBar: AppBar(title: const Text('Demo backups on this device')),
        body: !ref.watch(subscriptionProvider).hasCloudSync
            ? const Center(child: Text('Cloud backup requires Tier 3.'))
            : FutureBuilder<List<CloudBackupEntry>>(
                future: ref.read(cloudSyncProvider.notifier).listDemoBackups(),
                builder: (context, snapshot) {
                  if (snapshot.hasError) {
                    return const Center(
                        child: Text('Could not load demo backups.'));
                  }
                  if (!snapshot.hasData) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  return ListView(padding: const EdgeInsets.all(16), children: [
                    const Text(
                        'These copies are stored on this device for testing. They are not remote cloud backups. Original local files remain available.'),
                    const SizedBox(height: 16),
                    if (snapshot.data!.isEmpty)
                      const Text(
                          'No demo backups yet. Use Cloud Backup from Dashboard or Storage settings.'),
                    for (final entry in snapshot.data!)
                      ListTile(
                        leading: const Icon(Icons.description_outlined),
                        title: Text(entry.name),
                        subtitle: Text(
                            '${entry.sizeBytes} bytes · ${entry.backedUpAtUtc.toLocal()}'),
                      ),
                  ]);
                },
              ),
      );
}
