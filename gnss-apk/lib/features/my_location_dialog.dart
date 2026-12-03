import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/utm_coordinate.dart';
import '../data/location/reverse_geocoder.dart';
import '../domain/models/gps_fix.dart';

Future<void> showMyLocationDialog(BuildContext context, GpsFix fix) {
  return showDialog<void>(
    context: context,
    builder: (_) => _MyLocationDialog(fix: fix),
  );
}

class _MyLocationDialog extends StatefulWidget {
  final GpsFix fix;

  const _MyLocationDialog({required this.fix});

  @override
  State<_MyLocationDialog> createState() => _MyLocationDialogState();
}

class _MyLocationDialogState extends State<_MyLocationDialog> {
  late final Future<String?> _addressFuture;

  @override
  void initState() {
    super.initState();
    _addressFuture = ReverseGeocoder.lookup(
      widget.fix.latitudeDeg,
      widget.fix.longitudeDeg,
    );
  }

  @override
  Widget build(BuildContext context) {
    final fix = widget.fix;
    final utm = UtmCoordinate.fromLatLon(fix.latitudeDeg, fix.longitudeDeg);
    final theme = Theme.of(context);

    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520, maxHeight: 680),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'My Location',
                style: theme.textTheme.titleLarge?.copyWith(
                  color: theme.colorScheme.primary,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              Divider(color: theme.colorScheme.primary, thickness: 1.5),
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    children: [
                      _LocationRow(
                        label: 'Latitude',
                        value: '${fix.latitudeDeg.toStringAsFixed(6)}°',
                      ),
                      _LocationRow(
                        label: 'Longitude',
                        value: '${fix.longitudeDeg.toStringAsFixed(6)}°',
                      ),
                      _LocationRow(
                        label: 'Altitude MSL',
                        value: _measurement(fix.altitudeM, 'm'),
                      ),
                      _LocationRow(
                        label: 'Elevation',
                        value: _measurement(fix.altitudeM, 'm'),
                      ),
                      _LocationRow(
                        label: 'Accuracy',
                        value: '${fix.accuracyM.toStringAsFixed(1)} m',
                      ),
                      const _LocationRow(
                        label: 'Provider',
                        value: 'Device location service',
                      ),
                      _LocationRow(
                        label: 'Speed',
                        value: _measurement(fix.speedKmh, 'km/h'),
                      ),
                      _LocationRow(
                        label: 'Bearing',
                        value: _measurement(fix.headingDeg, '°'),
                      ),
                      _LocationRow(
                        label: 'UTM',
                        value: utm?.zoneLabel ?? 'Unavailable',
                      ),
                      _LocationRow(
                        label: 'Easting',
                        value: utm?.easting.toStringAsFixed(3) ?? 'Unavailable',
                      ),
                      _LocationRow(
                        label: 'Northing',
                        value:
                            utm?.northing.toStringAsFixed(3) ?? 'Unavailable',
                      ),
                      FutureBuilder<String?>(
                        future: _addressFuture,
                        builder: (context, snapshot) => _LocationRow(
                          label: 'Address',
                          value: snapshot.connectionState ==
                                  ConnectionState.waiting
                              ? 'Finding address…'
                              : snapshot.data ??
                                  'Address unavailable (internet required)',
                        ),
                      ),
                      _LocationRow(
                        label: 'Time',
                        value: _formatDateTime(fix.receivedAtUtc),
                      ),
                      const Padding(
                        padding: EdgeInsets.only(top: 8),
                        child: Align(
                          alignment: Alignment.centerRight,
                          child: Text(
                            'Address © OpenStreetMap contributors',
                            style: TextStyle(fontSize: 10),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const Divider(),
              Wrap(
                alignment: WrapAlignment.end,
                spacing: 8,
                children: [
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Cancel'),
                  ),
                  TextButton(
                    onPressed: _openMap,
                    child: const Text('View with Maps'),
                  ),
                  TextButton(
                    onPressed: _copyLocation,
                    child: const Text('Share'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  static String _measurement(double? value, String unit) {
    if (value == null) return 'Unavailable';
    return '${value.toStringAsFixed(2)} $unit';
  }

  static String _formatDateTime(DateTime utc) {
    final local = utc.toLocal();
    String pad(int value) => value.toString().padLeft(2, '0');
    return '${local.year}-${pad(local.month)}-${pad(local.day)} '
        '${pad(local.hour)}:${pad(local.minute)}:${pad(local.second)}';
  }

  Future<void> _openMap() async {
    final fix = widget.fix;
    final uri = Uri.https('www.google.com', '/maps/search/', {
      'api': '1',
      'query': '${fix.latitudeDeg},${fix.longitudeDeg}',
    });
    final launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!launched && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not open the maps application.')),
      );
    }
  }

  Future<void> _copyLocation() async {
    final fix = widget.fix;
    final text = '${fix.latitudeDeg.toStringAsFixed(6)}, '
        '${fix.longitudeDeg.toStringAsFixed(6)}';
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Location copied: $text')),
    );
  }
}

class _LocationRow extends StatelessWidget {
  final String label;
  final String value;

  const _LocationRow({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 142,
            child: Text(
              label,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(child: SelectableText(value)),
        ],
      ),
    );
  }
}
