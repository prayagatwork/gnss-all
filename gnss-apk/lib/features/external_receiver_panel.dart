import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/location/android_gnss_platform.dart';
import '../data/location/external_gnss_receiver.dart';
import 'gps_session_controller.dart';

class ExternalReceiverPanel extends ConsumerStatefulWidget {
  const ExternalReceiverPanel({super.key});
  @override
  ConsumerState<ExternalReceiverPanel> createState() =>
      _ExternalReceiverPanelState();
}

class _ExternalReceiverPanelState extends ConsumerState<ExternalReceiverPanel> {
  List<ExternalSerialPortInfo> _ports = const [];
  final _address = TextEditingController();
  final _baud = TextEditingController();
  String? _error;
  bool _loading = false;
  bool _connecting = false;

  @override
  void initState() {
    super.initState();
    final session = ref.read(gpsSessionProvider);
    _address.text = session.externalAddress;
    _baud.text = session.externalBaud;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted &&
          session.externalConnection != ExternalGnssConnection.bluetooth) {
        _refresh();
      }
    });
  }

  @override
  void dispose() {
    _address.dispose();
    _baud.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final ports =
          await ref.read(gpsSessionProvider.notifier).refreshExternalPorts();
      if (!mounted) return;
      setState(() => _ports = ports);
      if (ports.isNotEmpty &&
          !ports.any((port) => port.name == _address.text)) {
        _address.text = ports.first.name;
        await ref
            .read(gpsSessionProvider.notifier)
            .setExternalAddress(ports.first.name);
      }
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _connect({bool test = false}) async {
    setState(() {
      _connecting = true;
      _error = null;
    });
    try {
      final controller = ref.read(gpsSessionProvider.notifier);
      await controller.setExternalAddress(_address.text.trim());
      await controller.setExternalBaud(_baud.text.trim());
      if (test) {
        await controller.testExternalGnssConnection();
      } else {
        await controller.setGnssSource(GnssSource.external, connectNow: false);
        await controller.initializeGps();
      }
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    } finally {
      if (mounted) setState(() => _connecting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(gpsSessionProvider);
    final notifier = ref.read(gpsSessionProvider.notifier);
    final bluetooth =
        session.externalConnection == ExternalGnssConnection.bluetooth;
    final selected = _ports.any((port) => port.name == session.externalAddress)
        ? session.externalAddress
        : null;
    return ListView(padding: const EdgeInsets.all(18), children: [
      Text('Live GNSS source', style: Theme.of(context).textTheme.titleMedium),
      const SizedBox(height: 8),
      const Text(
          'The 7Semi L89 connects over USB OTG. Bluetooth Classic/SPP is also supported for receivers with a Bluetooth serial output.'),
      const SizedBox(height: 12),
      SegmentedButton<ExternalGnssConnection>(
        segments: const [
          ButtonSegment(
              value: ExternalGnssConnection.usb,
              label: Text('USB'),
              icon: Icon(Icons.usb)),
          ButtonSegment(
              value: ExternalGnssConnection.bluetooth,
              label: Text('Bluetooth'),
              icon: Icon(Icons.bluetooth))
        ],
        selected: {
          bluetooth
              ? ExternalGnssConnection.bluetooth
              : ExternalGnssConnection.usb
        },
        onSelectionChanged: _connecting || _loading
            ? null
            : (selection) async {
                await notifier.setExternalConnection(selection.first);
                if (!mounted) return;
                setState(() {
                  _ports = const [];
                  _error = null;
                });
                await _refresh();
              },
      ),
      const SizedBox(height: 12),
      if (bluetooth && AndroidGnssPlatform.isSupported)
        OutlinedButton.icon(
            icon: const Icon(Icons.settings_bluetooth),
            label: const Text('Pair in Android settings'),
            onPressed: () async {
              try {
                await AndroidGnssPlatform.openBluetoothSettings();
              } catch (error) {
                if (mounted) setState(() => _error = '$error');
              }
            }),
      OutlinedButton.icon(
          onPressed: _loading || _connecting ? null : _refresh,
          icon: const Icon(Icons.refresh),
          label: Text(_loading
              ? 'Loading receivers…'
              : bluetooth
                  ? 'Refresh paired receivers'
                  : 'Refresh USB receivers')),
      const SizedBox(height: 12),
      DropdownButtonFormField<String>(
        key: ValueKey('$selected-${_ports.length}-$bluetooth'),
        initialValue: selected,
        isExpanded: true,
        decoration: InputDecoration(
            labelText: bluetooth ? 'Paired Bluetooth receiver' : 'USB receiver',
            border: const OutlineInputBorder()),
        items: [
          for (final port in _ports)
            DropdownMenuItem(
                value: port.name,
                child: Text(port.label, overflow: TextOverflow.ellipsis))
        ],
        onChanged: _connecting
            ? null
            : (value) {
                if (value != null) {
                  _address.text = value;
                  notifier.setExternalAddress(value);
                }
              },
      ),
      if (!_loading && _ports.isEmpty)
        Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(bluetooth
                ? 'Pair a Classic/SPP receiver, then refresh.'
                : 'Attach the L89 through a USB OTG adapter, grant USB access, then refresh.')),
      const SizedBox(height: 12),
      TextField(
          controller: _address,
          enabled: !_connecting,
          decoration: InputDecoration(
              labelText: bluetooth ? 'Bluetooth address' : 'Port / address',
              border: const OutlineInputBorder()),
          onChanged: notifier.setExternalAddress),
      if (!bluetooth) ...[
        const SizedBox(height: 12),
        TextField(
            controller: _baud,
            enabled: !_connecting,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
                labelText: 'Baud rate',
                helperText:
                    'Use the receiver’s configured rate, e.g. 9600 or 115200.',
                border: OutlineInputBorder()),
            onChanged: notifier.setExternalBaud),
      ],
      const SizedBox(height: 16),
      FilledButton.icon(
          onPressed: _connecting || _loading ? null : () => _connect(),
          icon: const Icon(Icons.sensors),
          label:
              Text(_connecting ? 'Connecting…' : 'Connect external receiver')),
      OutlinedButton(
          onPressed:
              _connecting || _loading ? null : () => _connect(test: true),
          child: const Text('Test NMEA connection')),
      TextButton(
          onPressed: _connecting
              ? null
              : () async {
                  await notifier.setGnssSource(GnssSource.device,
                      connectNow: false);
                  await notifier.initializeGps();
                },
          child: const Text('Use device GPS instead')),
      const SizedBox(height: 8),
      Text(session.statusMessage),
      if (_error != null)
        Text(_error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error)),
      const Divider(height: 32),
      const Text(
          'GGA/RMC update location, altitude, speed and course. GSV/GSA update the satellite table and skyplot as data arrives. No satellite estimates are generated; stale readings clear after 10 seconds.'),
    ]);
  }
}
