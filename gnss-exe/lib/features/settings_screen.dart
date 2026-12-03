import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/location/external_gnss_receiver.dart';
import '../data/logging/live_txt_logger.dart';
import 'app_theme.dart';
import 'gps_session_controller.dart';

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
  final TextEditingController _externalAddressController =
      TextEditingController(text: 'COM3');
  final TextEditingController _externalBaudController =
      TextEditingController(text: '9600');
  final TextEditingController _customLogDirectoryController =
      TextEditingController();
  final FocusNode _externalAddressFocus = FocusNode();
  final FocusNode _externalBaudFocus = FocusNode();
  final FocusNode _customLogDirectoryFocus = FocusNode();
  List<ExternalSerialPortInfo>? _externalPorts;
  String? _syncedExternalAddress;
  String? _syncedExternalBaud;
  String? _syncedCustomLogDirectory;

  @override
  void initState() {
    super.initState();
    _selectedTheme = widget.currentTheme;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _refreshExternalPorts();
    });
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
  void dispose() {
    _externalAddressController.dispose();
    _externalBaudController.dispose();
    _customLogDirectoryController.dispose();
    _externalAddressFocus.dispose();
    _externalBaudFocus.dispose();
    _customLogDirectoryFocus.dispose();
    super.dispose();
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
                onTap: () => _openSubSettings(
                  'Record settings',
                  _buildRecordSettings(),
                ),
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
              const SizedBox(height: 12),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 18),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: Theme.of(context)
                        .colorScheme
                        .primaryContainer
                        .withValues(alpha: 0.45),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Padding(
                    padding: EdgeInsets.all(14),
                    child: Text(
                      'GNSS TrackMap uses this device’s location service by default. '
                      'Configure External GNSS when a USB, Bluetooth, or serial '
                      'receiver is used as the fallback source.',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 13),
                    ),
                  ),
                ),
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
            const _SettingsRow(
              icon: Icons.map_outlined,
              title: 'Map configuration',
              subtitle: 'OpenStreetMap with current fix and path markers',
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
              builder: (context, rebuildAppearance) {
                return Padding(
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
                );
              },
            ),
          ],
        );
      },
    );
  }

  Widget _buildExternalGnssSettings() {
    return Consumer(
      builder: (context, ref, _) {
        final session = ref.watch(gpsSessionProvider);
        final notifier = ref.read(gpsSessionProvider.notifier);
        _syncExternalControllers(session);

        return ListView(
          children: [
            const _SettingsSectionHeader(title: 'Position source'),
            _SettingsControlRow(
              icon: Icons.gps_fixed,
              title: 'GNSS source',
              subtitle: session.gnssSource == GnssSource.device
                  ? 'Use this computer/device location service'
                  : 'Read NMEA fixes from the configured external receiver',
              child: SegmentedButton<GnssSource>(
                segments: const [
                  ButtonSegment(
                    value: GnssSource.device,
                    label: Text('Device GPS'),
                    icon: Icon(Icons.devices_outlined),
                  ),
                  ButtonSegment(
                    value: GnssSource.external,
                    label: Text('External'),
                    icon: Icon(Icons.satellite_alt_outlined),
                  ),
                ],
                selected: {session.gnssSource},
                onSelectionChanged: (selection) => notifier.setGnssSource(
                  selection.first,
                  connectNow: false,
                ),
              ),
            ),
            const Divider(height: 28),
            const _SettingsSectionHeader(title: 'External receiver'),
            _SettingsControlRow(
              icon: Icons.cable_outlined,
              title: 'Connection',
              subtitle: 'USB and Bluetooth receivers are read as serial ports',
              child: SegmentedButton<ExternalGnssConnection>(
                segments: const [
                  ButtonSegment(
                    value: ExternalGnssConnection.usb,
                    label: Text('USB'),
                  ),
                  ButtonSegment(
                    value: ExternalGnssConnection.serial,
                    label: Text('Serial'),
                  ),
                  ButtonSegment(
                    value: ExternalGnssConnection.bluetooth,
                    label: Text('Bluetooth'),
                  ),
                ],
                selected: {session.externalConnection},
                onSelectionChanged: (selection) =>
                    notifier.setExternalConnection(selection.first),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
              child: DropdownButtonFormField<String>(
                initialValue: _selectedPortDropdownValue(
                  session.externalAddress,
                ),
                items: [
                  if (_selectedPortValue(session.externalAddress) == null &&
                      session.externalAddress.trim().isNotEmpty)
                    DropdownMenuItem(
                      value: session.externalAddress.trim(),
                      child: Text(
                        '${session.externalAddress.trim()} (manual override)',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  for (final port in _externalPorts ?? const [])
                    DropdownMenuItem(
                      value: port.name,
                      child: Text(port.label, overflow: TextOverflow.ellipsis),
                    ),
                ],
                decoration: const InputDecoration(
                  labelText: 'Detected ports',
                  prefixIcon: Icon(Icons.settings_input_hdmi_outlined),
                  helperText:
                      'Use the field below to override when a port is not listed.',
                  border: OutlineInputBorder(),
                ),
                hint: const Text('Choose a detected receiver port'),
                onChanged: (value) {
                  if (value == null) return;
                  _externalAddressController.text = value;
                  notifier.setExternalAddress(value);
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
              child: TextField(
                controller: _externalAddressController,
                focusNode: _externalAddressFocus,
                decoration: const InputDecoration(
                  labelText: 'Port / address',
                  hintText: 'COM3, /dev/ttyUSB0, or Bluetooth serial port',
                  prefixIcon: Icon(Icons.settings_input_component_outlined),
                  border: OutlineInputBorder(),
                ),
                onChanged: notifier.setExternalAddress,
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 4),
              child: Align(
                alignment: Alignment.centerRight,
                child: OutlinedButton.icon(
                  onPressed: () {
                    final address = _externalAddressController.text.trim();
                    if (address.isEmpty) return;
                    notifier.setExternalAddress(address);
                  },
                  icon: const Icon(Icons.edit_location_alt_outlined),
                  label: const Text('Use typed port'),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
              child: TextField(
                controller: _externalBaudController,
                focusNode: _externalBaudFocus,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Baud rate',
                  hintText: '9600',
                  prefixIcon: Icon(Icons.speed_outlined),
                  border: OutlineInputBorder(),
                ),
                onChanged: notifier.setExternalBaud,
              ),
            ),
            _SettingsRow(
              icon: Icons.refresh,
              title: 'Refresh receiver ports',
              subtitle: _externalPorts == null
                  ? 'Scan available serial, USB serial and Bluetooth serial ports'
                  : '${_externalPorts!.length} port(s) detected',
              onTap: _refreshExternalPorts,
            ),
            _SettingsRow(
              icon: Icons.sensors_outlined,
              iconColor: Colors.green,
              title: 'Test external GNSS',
              subtitle: session.statusMessage,
              onTap: notifier.testExternalGnssConnection,
            ),
            _SettingsRow(
              icon: Icons.play_circle_outline,
              title: 'Start external GNSS now',
              subtitle: 'Reconnect the live dashboard using these settings',
              onTap: () async {
                if (session.gnssSource == GnssSource.external) {
                  await notifier.initializeGps();
                } else {
                  await notifier.setGnssSource(GnssSource.external);
                }
              },
            ),
            const Divider(height: 28),
            const _SettingsRow(
              icon: Icons.info_outline,
              title: 'NMEA support',
              subtitle:
                  'Reads standard GGA and RMC NMEA sentences for position, altitude, speed and course.',
            ),
          ],
        );
      },
    );
  }

  Widget _buildStorageSettings() {
    return Consumer(
      builder: (context, ref, _) {
        final session = ref.watch(gpsSessionProvider);
        final notifier = ref.read(gpsSessionProvider.notifier);
        final path = session.savedLogPath;
        _syncCustomLogDirectoryController(session);
        return ListView(
          children: [
            const _SettingsSectionHeader(title: 'Log storage'),
            _SettingsControlRow(
              icon: Icons.folder_open_outlined,
              title: 'GPS log storage',
              subtitle: _storageSubtitle(session),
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
                  ButtonSegment(
                    value: GpsLogStorage.custom,
                    label: Text('Custom'),
                  ),
                ],
                selected: {session.logStorage},
                onSelectionChanged: (selection) =>
                    notifier.setLogStorage(selection.first),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
              child: TextField(
                controller: _customLogDirectoryController,
                focusNode: _customLogDirectoryFocus,
                enabled: session.logStorage == GpsLogStorage.custom,
                decoration: InputDecoration(
                  labelText: 'Custom storage path',
                  hintText: 'Paste or browse to a folder',
                  prefixIcon: const Icon(Icons.folder_outlined),
                  border: const OutlineInputBorder(),
                  suffixIcon: IconButton(
                    tooltip: 'Browse folder',
                    onPressed: session.logStorage == GpsLogStorage.custom
                        ? () => _browseCustomLogDirectory(notifier)
                        : null,
                    icon: const Icon(Icons.folder_open_outlined),
                  ),
                ),
                onChanged: notifier.setCustomLogDirectory,
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
              child: FutureBuilder<String>(
                future: LiveTxtLogger.logDirectoryPath(
                  session.logStorage,
                  customDirectory: session.customLogDirectory,
                ),
                builder: (context, snapshot) {
                  final value = snapshot.hasError
                      ? '${snapshot.error}'
                      : snapshot.data ?? 'Resolving storage folder...';
                  return Text(
                    'Active folder: $value',
                    style: Theme.of(context).textTheme.bodySmall,
                  );
                },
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
              subtitle: 'Finish writing the current TXT file',
              onTap: () async {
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

  Future<void> _openCurrentLog(BuildContext context, String path) async {
    final opened = await launchUrl(
      Uri.file(path),
      mode: LaunchMode.externalApplication,
    );
    if (!context.mounted || opened) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Could not open $path')),
    );
  }

  Future<void> _browseCustomLogDirectory(
    GpsSessionController notifier,
  ) async {
    final path = await FilePicker.getDirectoryPath(
      dialogTitle: 'Choose GPS log storage folder',
      initialDirectory: _customLogDirectoryController.text.trim().isEmpty
          ? null
          : _customLogDirectoryController.text.trim(),
    );
    if (path == null) return;
    _customLogDirectoryController.text = path;
    await notifier.setCustomLogDirectory(path);
  }

  void _syncExternalControllers(GpsSessionState session) {
    if (!_externalAddressFocus.hasFocus &&
        _syncedExternalAddress != session.externalAddress) {
      _externalAddressController.text = session.externalAddress;
      _syncedExternalAddress = session.externalAddress;
    }
    if (!_externalBaudFocus.hasFocus &&
        _syncedExternalBaud != session.externalBaud) {
      _externalBaudController.text = session.externalBaud;
      _syncedExternalBaud = session.externalBaud;
    }
  }

  void _syncCustomLogDirectoryController(GpsSessionState session) {
    if (!_customLogDirectoryFocus.hasFocus &&
        _syncedCustomLogDirectory != session.customLogDirectory) {
      _customLogDirectoryController.text = session.customLogDirectory;
      _syncedCustomLogDirectory = session.customLogDirectory;
    }
  }

  String _storageSubtitle(GpsSessionState session) {
    switch (session.logStorage) {
      case GpsLogStorage.appDocuments:
        return 'Documents/GNSS TrackMap/Logs';
      case GpsLogStorage.temporary:
        return 'Temporary GNSS TrackMap/Logs folder';
      case GpsLogStorage.custom:
        final path = session.customLogDirectory.trim();
        return path.isEmpty ? 'Custom folder not set' : path;
    }
  }

  String? _selectedPortValue(String address) {
    final ports = _externalPorts;
    if (ports == null) return null;
    for (final port in ports) {
      if (port.name == address) return address;
    }
    return null;
  }

  String? _selectedPortDropdownValue(String address) {
    final trimmed = address.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  void _refreshExternalPorts() {
    final ports = ref.read(gpsSessionProvider.notifier).externalPorts();
    setState(() => _externalPorts = ports);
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
