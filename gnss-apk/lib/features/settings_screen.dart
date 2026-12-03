import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/logging/live_txt_logger.dart';
import 'app_theme.dart';
import 'cloud_sync_controller.dart';
import 'gps_session_controller.dart';
import 'subscription_controller.dart';
import 'subscription_screen.dart';
import 'external_receiver_panel.dart';
import 'cloud_backups_screen.dart';
import '../core/integration_config.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  final AppThemeChoice currentTheme;
  final ValueChanged<AppThemeChoice> onThemeChanged;

  const SettingsScreen({
    super.key,
    required this.currentTheme,
    required this.onThemeChanged,
  });

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  late AppThemeChoice _selectedTheme;
  @override
  void initState() {
    super.initState();
    _selectedTheme = widget.currentTheme;
  }

  @override
  void didUpdateWidget(covariant SettingsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.currentTheme != oldWidget.currentTheme &&
        widget.currentTheme != _selectedTheme) {
      _selectedTheme = widget.currentTheme;
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(gpsSessionProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 780),
          child: ListView(
            padding: const EdgeInsets.symmetric(vertical: 8),
            children: [
              _SettingsCategoryTile(
                icon: Icons.tune,
                title: 'Record settings',
                subtitle: 'Configure recording interval and accuracy',
                onTap: () =>
                    _openSubSettings('Record settings', _buildRecordSettings()),
              ),
              _SettingsCategoryTile(
                icon: Icons.monitor_outlined,
                title: 'Display settings',
                subtitle: 'Customize units, map and appearance',
                onTap: () => _openSubSettings(
                  'Display settings',
                  _buildDisplaySettings(),
                ),
              ),
              _SettingsCategoryTile(
                icon: Icons.satellite_alt_outlined,
                title: 'External GNSS device',
                subtitle: session.gnssSource == GnssSource.device
                    ? 'Use built-in device GPS'
                    : 'External ${_externalConnectionLabel(session.externalConnection)} GNSS',
                onTap: () => _openSubSettings(
                  'External GNSS device',
                  _buildExternalGnssSettings(),
                ),
              ),
              _SettingsCategoryTile(
                icon: Icons.storage_outlined,
                title: 'Storage settings',
                subtitle: 'Manage TXT files and recorded data',
                onTap: () => _openSubSettings(
                  'Storage settings',
                  _buildStorageSettings(),
                ),
              ),
              _SettingsCategoryTile(
                icon: Icons.workspace_premium_outlined,
                title: 'Manage subscription',
                subtitle: ref.watch(subscriptionProvider).isActive
                    ? '${ref.watch(subscriptionProvider).label} active'
                    : 'View and manage your subscription',
                onTap: () => _openSubSettings(
                  'Manage subscription',
                  _buildSubscriptionSettings(),
                ),
              ),
              const SizedBox(height: 12),
              _SubscriptionBanner(
                subscription: ref.watch(subscriptionProvider),
                onSubscribe: () {
                  _openSubSettings(
                    'Manage subscription',
                    _buildSubscriptionSettings(),
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _openSubSettings(String title, Widget content) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => Scaffold(
          appBar: AppBar(title: Text(title)),
          body: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 780),
              child: content,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildRecordSettings() {
    return Consumer(
      builder: (context, ref, _) {
        final session = ref.watch(gpsSessionProvider);
        final mode =
            session.recordMode == RecordMode.time ? 'Time' : 'Distance';
        final unit =
            session.recordMode == RecordMode.time ? 'seconds' : 'meters';
        return ListView(
          children: [
            const _SettingsSectionHeader(title: 'Path recording'),
            _SettingsRow(
              icon: Icons.fact_check_outlined,
              title: 'Record profile: General',
              subtitle:
                  '$mode • every ${session.recordEvery.toStringAsFixed(1)} $unit',
            ),
            _SettingsRow(
              icon: Icons.gps_fixed,
              title: 'Required accuracy',
              subtitle: session.filterByAccuracy
                  ? 'Ignore fixes worse than '
                      '${session.requiredAccuracyM.toStringAsFixed(1)} m'
                  : 'Accuracy filtering is off',
            ),
            const _SettingsRow(
              icon: Icons.speed_outlined,
              title: 'Live speed',
              subtitle: 'Instantaneous speed from the device location provider',
            ),
            const _SettingsRow(
              icon: Icons.terrain_outlined,
              title: 'Altitude source',
              subtitle: 'Displayed only when supplied by the location provider',
            ),
            const _SettingsRow(
              icon: Icons.pause_circle_outline,
              title: 'Pause and resume',
              subtitle: 'Recording duration excludes time spent paused',
            ),
            const Divider(height: 28),
            const _SettingsSectionHeader(title: 'Device GPS'),
            _SettingsRow(
              icon: Icons.refresh,
              title: 'Retry GPS connection',
              subtitle: session.statusMessage.isEmpty
                  ? 'Restart the live location stream'
                  : session.statusMessage,
              onTap: () =>
                  ref.read(gpsSessionProvider.notifier).initializeGps(),
            ),
            _SettingsRow(
              icon: Icons.settings_outlined,
              title: 'Open system location settings',
              subtitle: 'Enable Location for Windows or this device',
              onTap: () =>
                  ref.read(gpsSessionProvider.notifier).openLocationSettings(),
            ),
          ],
        );
      },
    );
  }

  Widget _buildDisplaySettings() {
    return Consumer(
      builder: (context, ref, _) {
        final session = ref.watch(gpsSessionProvider);
        final notifier = ref.read(gpsSessionProvider.notifier);
        return ListView(
          children: [
            const _SettingsSectionHeader(title: 'Map and measurements'),
            _SettingsControlRow(
              icon: Icons.straighten,
              title: 'Measurement units',
              subtitle: session.measurementUnits == MeasurementUnits.metric
                  ? 'Distance: kilometers • Altitude: meters • Speed: km/h'
                  : 'Distance: miles • Altitude: feet • Speed: mph',
              child: SegmentedButton<MeasurementUnits>(
                segments: const [
                  ButtonSegment(
                    value: MeasurementUnits.metric,
                    label: Text('Metric'),
                  ),
                  ButtonSegment(
                    value: MeasurementUnits.imperial,
                    label: Text('Imperial'),
                  ),
                ],
                selected: {session.measurementUnits},
                onSelectionChanged: (selection) =>
                    notifier.setMeasurementUnits(selection.first),
              ),
            ),
            _SettingsRow(
              icon: Icons.map_outlined,
              title: 'Map configuration',
              subtitle: ref.watch(subscriptionProvider).hasGoogleMaps
                  ? IntegrationConfig.hasGoogleMaps
                      ? 'Google road and satellite maps'
                      : 'Google Maps demo · live route preview; imagery awaits a key'
                  : 'OpenStreetMap with current fix and path markers',
            ),
            const _SettingsRow(
              icon: Icons.my_location_outlined,
              title: 'Automatic map focus',
              subtitle: 'Centers the map when the first valid GPS fix arrives',
            ),
            const _SettingsRow(
              icon: Icons.explore_outlined,
              title: 'Bearing indicator',
              subtitle: 'Shown when the device supplies a valid heading',
            ),
            const Divider(height: 28),
            const _SettingsSectionHeader(title: 'Appearance'),
            StatefulBuilder(
              builder: (context, rebuildAppearance) => Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                child: SegmentedButton<AppThemeChoice>(
                  segments: const [
                    ButtonSegment(
                      value: AppThemeChoice.redWhite,
                      label: Text('Red & White'),
                      icon: Icon(Icons.circle_outlined),
                    ),
                    ButtonSegment(
                      value: AppThemeChoice.blueBlackWhite,
                      label: Text('Blue & Black'),
                      icon: Icon(Icons.contrast),
                    ),
                  ],
                  selected: {_selectedTheme},
                  onSelectionChanged: (selection) {
                    final choice = selection.first;
                    setState(() => _selectedTheme = choice);
                    rebuildAppearance(() {});
                    widget.onThemeChanged(choice);
                  },
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildExternalGnssSettings() => const ExternalReceiverPanel();

  Widget _buildStorageSettings() {
    return Consumer(
      builder: (context, ref, _) {
        final session = ref.watch(gpsSessionProvider);
        final notifier = ref.read(gpsSessionProvider.notifier);
        final subscription = ref.watch(subscriptionProvider);
        final cloud = ref.watch(cloudSyncProvider);
        final path = session.savedLogPath;
        return ListView(
          children: [
            const _SettingsSectionHeader(title: 'Log storage'),
            _SettingsControlRow(
              icon: Icons.folder_open_outlined,
              title: 'GPS log storage',
              subtitle: session.logStorage == GpsLogStorage.appDocuments
                  ? 'Documents/GNSS TrackMap/Logs'
                  : 'Temporary GNSS TrackMap/Logs folder',
              child: SegmentedButton<GpsLogStorage>(
                segments: const [
                  ButtonSegment(
                    value: GpsLogStorage.appDocuments,
                    label: Text('Documents'),
                  ),
                  ButtonSegment(
                    value: GpsLogStorage.temporary,
                    label: Text('Temp'),
                  ),
                ],
                selected: {session.logStorage},
                onSelectionChanged: (selection) =>
                    notifier.setLogStorage(selection.first),
              ),
            ),
            _SettingsControlRow(
              icon: Icons.description_outlined,
              title: 'Export format',
              subtitle: session.exportFormat == LiveLogFormat.txt
                  ? 'TXT with semicolon-separated points'
                  : 'CSV with comma-separated points',
              child: SegmentedButton<LiveLogFormat>(
                segments: const [
                  ButtonSegment(value: LiveLogFormat.txt, label: Text('TXT')),
                  ButtonSegment(value: LiveLogFormat.csv, label: Text('CSV')),
                ],
                selected: {session.exportFormat},
                onSelectionChanged: (selection) =>
                    notifier.setExportFormat(selection.first),
              ),
            ),
            _SettingsRow(
              icon: Icons.analytics_outlined,
              title: 'Storage statistics',
              subtitle:
                  '${session.pathPoints.length} point(s) in the current path',
            ),
            _SettingsRow(
              icon: cloud.isSyncing ? Icons.sync : Icons.cloud_upload_outlined,
              iconColor: Colors.teal,
              title: 'Cloud backup · Tier 3',
              subtitle: subscription.hasCloudSync
                  ? cloud.message
                  : 'Tier 3 is required for cloud backup',
              actionLabel: subscription.hasCloudSync ? 'Sync' : null,
              onTap: subscription.hasCloudSync && !cloud.isSyncing
                  ? () async {
                      try {
                        final result = await ref
                            .read(cloudSyncProvider.notifier)
                            .sync(storage: session.logStorage);
                        if (!context.mounted || result == null) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text(result.message)),
                        );
                      } catch (error) {
                        if (!context.mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text('Cloud sync failed: $error')),
                        );
                      }
                    }
                  : null,
            ),
            if (IntegrationConfig.demoMode &&
                !IntegrationConfig.hasCloudBackend)
              _SettingsRow(
                  icon: Icons.folder_copy_outlined,
                  title: 'View demo backups',
                  subtitle: 'Copies on this device; no remote upload',
                  onTap: subscription.hasCloudSync
                      ? () => Navigator.of(context).push(MaterialPageRoute(
                          builder: (_) => const CloudBackupsScreen()))
                      : null),
            _SettingsRow(
              icon: Icons.lock_outline,
              title: 'Current log',
              subtitle: path == null || path.isEmpty
                  ? 'No TXT file created yet'
                  : path,
              actionLabel: path == null || path.isEmpty ? null : 'Open',
              onTap: path == null || path.isEmpty
                  ? null
                  : () => _openCurrentLog(context, path),
            ),
            const Divider(height: 28),
            const _SettingsSectionHeader(title: 'Actions'),
            _SettingsRow(
              icon: Icons.save_outlined,
              iconColor: Colors.green,
              title: 'Save and lock log',
              subtitle: subscription.canSaveData
                  ? 'Finish writing the current TXT file'
                  : 'Requires Tier 1 or higher',
              onTap: !subscription.canSaveData
                  ? null
                  : () async {
                      final savedPath = await notifier.saveLog();
                      if (!context.mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            savedPath == null
                                ? 'No recorded path to save.'
                                : 'Saved to $savedPath',
                          ),
                        ),
                      );
                    },
            ),
            _SettingsRow(
              icon: Icons.delete_sweep_outlined,
              iconColor: Colors.red,
              title: 'Clear current log',
              subtitle: 'Discard the current path and unlocked TXT file',
              onTap: () async {
                await notifier.clearLog();
                if (!context.mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Current path cleared.')),
                );
              },
            ),
          ],
        );
      },
    );
  }

  Widget _buildSubscriptionSettings() => const SubscriptionPanel();

  Future<void> _openCurrentLog(BuildContext context, String path) async {
    final opened = await launchUrl(
      Uri.file(path),
      mode: LaunchMode.externalApplication,
    );
    if (!context.mounted || opened) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text('Could not open $path')));
  }

  String _externalConnectionLabel(ExternalGnssConnection connection) {
    return switch (connection) {
      ExternalGnssConnection.usb => 'USB',
      ExternalGnssConnection.serial => 'Serial',
      ExternalGnssConnection.bluetooth => 'Bluetooth',
    };
  }
}

class _SettingsCategoryTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  const _SettingsCategoryTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        leading: Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            color: colors.primaryContainer,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(icon, color: colors.primary),
        ),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
        subtitle: Text(subtitle),
        trailing: const Icon(Icons.chevron_right),
        onTap: onTap,
      ),
    );
  }
}

class _SubscriptionBanner extends StatelessWidget {
  final SubscriptionState subscription;
  final VoidCallback? onSubscribe;
  const _SubscriptionBanner({required this.subscription, this.onSubscribe});
  @override
  Widget build(BuildContext context) => Card(
        margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
        child: ListTile(
          title: Text(subscription.label),
          subtitle: Text(subscription.canSaveData
              ? 'Local saving enabled${subscription.hasCloudSync ? ' · Cloud backup enabled' : ''}'
              : 'Live preview only · saving requires Tier 1'),
          trailing: onSubscribe == null
              ? null
              : IconButton(
                  tooltip: 'Manage subscription',
                  icon: const Icon(Icons.chevron_right),
                  onPressed: onSubscribe),
        ),
      );
}

class _SettingsSectionHeader extends StatelessWidget {
  final String title;

  const _SettingsSectionHeader({required this.title});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      color: Theme.of(context).colorScheme.primaryContainer,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
      child: Text(
        title.toUpperCase(),
        style: TextStyle(
          color: Theme.of(context).colorScheme.primary,
          fontSize: 12,
          fontWeight: FontWeight.bold,
          letterSpacing: 0.7,
        ),
      ),
    );
  }
}

class _SettingsRow extends StatelessWidget {
  final IconData icon;
  final Color? iconColor;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;
  final String? actionLabel;

  const _SettingsRow({
    required this.icon,
    this.iconColor,
    required this.title,
    required this.subtitle,
    this.onTap,
    this.actionLabel,
  });

  @override
  Widget build(BuildContext context) {
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 5),
      leading: Icon(
        icon,
        color: iconColor ?? Theme.of(context).colorScheme.primary,
      ),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w500)),
      subtitle: Text(subtitle),
      trailing: onTap == null
          ? null
          : actionLabel == null
              ? const Icon(Icons.chevron_right)
              : TextButton(onPressed: onTap, child: Text(actionLabel!)),
      onTap: onTap,
    );
  }
}

class _SettingsControlRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final Widget child;

  const _SettingsControlRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        alignment: WrapAlignment.spaceBetween,
        spacing: 16,
        runSpacing: 10,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 430),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, color: Theme.of(context).colorScheme.primary),
                const SizedBox(width: 16),
                Flexible(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: const TextStyle(fontWeight: FontWeight.w500),
                      ),
                      Text(subtitle),
                    ],
                  ),
                ),
              ],
            ),
          ),
          child,
        ],
      ),
    );
  }
}
