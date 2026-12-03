import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../data/maps/map_tile_source.dart';
import '../data/maps/offline_tile_store.dart';
import '../domain/models/session_statistics.dart';
import 'cloud_sync_controller.dart';
import 'gps_session_controller.dart';
import 'my_location_dialog.dart';
import 'responsive.dart';
import 'recording_dialogs.dart';
import 'path_summary_screen.dart';
import 'geotag_camera_screen.dart';
import 'subscription_controller.dart';
import 'subscription_screen.dart';
import 'google_track_map.dart';

class DashboardScreen extends ConsumerStatefulWidget {
  const DashboardScreen({super.key});

  @override
  ConsumerState<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends ConsumerState<DashboardScreen> {
  bool _showMap = true;

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(gpsSessionProvider);
    final subscription = ref.watch(subscriptionProvider);
    final fix = session.currentFix;
    final colorScheme = Theme.of(context).colorScheme;

    return ColoredBox(
      color: colorScheme.surface,
      child: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final compactHeight = constraints.maxHeight < 720;
            final veryCompactHeight = constraints.maxHeight < 560;
            final contentPadding = veryCompactHeight
                ? const EdgeInsets.symmetric(horizontal: 14, vertical: 4)
                : compactHeight
                    ? const EdgeInsets.symmetric(horizontal: 16, vertical: 6)
                    : Responsive.screenPadding(context);
            final spacing = Responsive.elementSpacing(context);
            final gap = veryCompactHeight
                ? 4.0
                : compactHeight
                    ? 6.0
                    : spacing;
            final metricColumns = constraints.maxWidth < 600 ? 2 : 4;
            final metrics = [
              _MetricCard(
                'Latitude',
                _formatLatitude(fix?.latitudeDeg),
                compact: true,
                columns: metricColumns,
                fillWidth: true,
              ),
              _MetricCard(
                'Longitude',
                _formatLongitude(fix?.longitudeDeg),
                compact: true,
                columns: metricColumns,
                fillWidth: true,
              ),
              _MetricCard(
                'Altitude MSL',
                _formatAltitude(fix?.altitudeM, session.measurementUnits),
                compact: true,
                columns: metricColumns,
                fillWidth: true,
              ),
              _BearingCard(
                fix?.headingDeg,
                error: fix?.bearingError,
                compact: true,
                columns: metricColumns,
                fillWidth: true,
              ),
              _MetricCard(
                'Speed',
                _formatSpeed(fix?.speedKmh, session.measurementUnits),
                compact: true,
                columns: metricColumns,
                fillWidth: true,
              ),
              _MetricCard(
                'Accuracy',
                _formatDistance(fix?.accuracyM, session.measurementUnits),
                compact: true,
                columns: metricColumns,
                fillWidth: true,
              ),
              _MetricCard(
                'Last Update',
                fix == null ? '--' : _formatTime(fix.receivedAtUtc),
                compact: true,
                columns: metricColumns,
                fillWidth: true,
              ),
              _MetricCard(
                'Path',
                _formatPathDistance(
                    session.totalDistance, session.measurementUnits),
                compact: true,
                columns: metricColumns,
                fillWidth: true,
              ),
            ];
            final statistics = SessionStatistics.fromPoints(
              session.pathPoints,
              trackDistanceMeters: session.totalDistance,
              totalDurationOverride: session.totalDuration,
              movementDurationOverride: session.movementDuration,
            );
            final contentWidth =
                constraints.maxWidth - contentPadding.horizontal;
            final actionCount = session.isRecording ? 6 : 5;
            final actionColumns =
                _actionColumnCount(contentWidth, actionCount, spacing);
            final actionRows = (actionCount / actionColumns).ceil();
            final actionHeight = actionRows * 38 + (actionRows - 1) * spacing;
            final panelHeight = math.max(
              220.0,
              constraints.maxHeight -
                  contentPadding.vertical -
                  (metrics.length / metricColumns).ceil() * (52 + gap) -
                  48 -
                  4 -
                  64 -
                  gap * 2 -
                  actionHeight,
            );

            return SingleChildScrollView(
              padding: contentPadding,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (!subscription.canSaveData)
                    Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Row(children: [
                          const Expanded(
                              child: Text(
                                  'Live preview · saving requires Tier 1',
                                  style: TextStyle(fontSize: 12))),
                          TextButton(
                              onPressed: () => Navigator.of(context).push(
                                  MaterialPageRoute(
                                      builder: (_) =>
                                          const SubscriptionScreen())),
                              child: const Text('Plans')),
                        ])),
                  for (var index = 0;
                      index < metrics.length;
                      index += metricColumns) ...[
                    _fixedRow(
                      spacing: spacing,
                      children: metrics.sublist(index,
                          math.min(index + metricColumns, metrics.length)),
                    ),
                    SizedBox(height: gap),
                  ],
                  Center(
                    child: SegmentedButton<bool>(
                      segments: const [
                        ButtonSegment(
                          value: true,
                          icon: Icon(Icons.map_outlined),
                          label: Text('Map'),
                        ),
                        ButtonSegment(
                          value: false,
                          icon: Icon(Icons.info_outline),
                          label: Text('Details'),
                        ),
                      ],
                      selected: {_showMap},
                      onSelectionChanged: (value) {
                        setState(() => _showMap = value.first);
                      },
                    ),
                  ),
                  const SizedBox(height: 4),
                  SizedBox(
                    height: panelHeight,
                    child: _showMap
                        ? subscription.hasGoogleMaps
                            ? GoogleTrackMap(
                                fix: session.currentFix,
                                points: session.pathPoints)
                            : _MapPanel(
                                session: session,
                                subscription: subscription,
                              )
                        : Column(
                            children: [
                              _SatelliteSummary(
                                  compact: true, session: session),
                              const SizedBox(height: 4),
                              _GpsStatusPanel(session: session, compact: true),
                            ],
                          ),
                  ),
                  SizedBox(height: gap),
                  _SessionTickers(
                    statistics: statistics,
                    units: session.measurementUnits,
                    compact: true,
                  ),
                  SizedBox(height: gap),
                  _ActionBar(session: session, compact: true),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  // --- Helper Methods ---

  String _formatLatitude(double? value) {
    if (value == null) return '--';
    final hemi = value >= 0 ? 'N' : 'S';
    return '${value.abs().toStringAsFixed(6)}° $hemi';
  }

  String _formatLongitude(double? value) {
    if (value == null) return '--';
    final hemi = value >= 0 ? 'E' : 'W';
    return '${value.abs().toStringAsFixed(6)}° $hemi';
  }

  String _formatAltitude(double? meters, MeasurementUnits units) {
    if (meters == null) return '--';
    if (units == MeasurementUnits.imperial) {
      return '${(meters * 3.28084).toStringAsFixed(1)} ft';
    }
    return '${meters.toStringAsFixed(1)} m';
  }

  String _formatDistance(double? meters, MeasurementUnits units) {
    if (meters == null) return '--';
    if (units == MeasurementUnits.imperial) {
      return '${(meters * 3.28084).toStringAsFixed(1)} ft';
    }
    return '${meters.toStringAsFixed(1)} m';
  }

  String _formatSpeed(double? kmh, MeasurementUnits units) {
    if (kmh == null) return '--';
    if (units == MeasurementUnits.imperial) {
      return '${(kmh * 0.621371).toStringAsFixed(1)} mph';
    }
    return '${kmh.toStringAsFixed(1)} km/h';
  }

  String _formatPathDistance(double meters, MeasurementUnits units) {
    if (units == MeasurementUnits.imperial) {
      final miles = meters / 1609.344;
      return '${miles.toStringAsFixed(3)} mi';
    }
    return '${(meters / 1000).toStringAsFixed(3)} km';
  }

  String _formatTime(DateTime utc) {
    final local = utc.toLocal();
    String pad(int value) => value.toString().padLeft(2, '0');
    return '${pad(local.hour)}:${pad(local.minute)}:${pad(local.second)}';
  }
}

class _SessionTickers extends StatelessWidget {
  final SessionStatistics statistics;
  final MeasurementUnits units;
  final bool compact;

  const _SessionTickers({
    required this.statistics,
    required this.units,
    required this.compact,
  });

  @override
  Widget build(BuildContext context) {
    final items = [
      ('Points', '${statistics.pointCount}'),
      ('Track', _formatDistance(statistics.trackDistanceMeters, units)),
      ('Duration', _formatDuration(statistics.totalDuration)),
      ('Avg Speed', _formatSpeed(statistics.averageSpeedKmh, units)),
    ];

    return _fixedRow(
      spacing: Responsive.elementSpacing(context),
      children: items
          .map((item) => _Ticker(
                label: item.$1,
                value: item.$2,
                compact: compact,
                fillWidth: true,
              ))
          .toList(growable: false),
    );
  }

  static String _formatDistance(double meters, MeasurementUnits units) {
    if (units == MeasurementUnits.imperial) {
      final miles = meters / 1609.344;
      return miles >= 0.1
          ? '${miles.toStringAsFixed(2)} mi'
          : '${(meters * 3.28084).toStringAsFixed(1)} ft';
    }
    return meters >= 1000
        ? '${(meters / 1000).toStringAsFixed(2)} km'
        : '${meters.toStringAsFixed(1)} m';
  }

  static String _formatSpeed(double? speed, MeasurementUnits units) {
    if (speed == null) return '--';
    if (units == MeasurementUnits.imperial) {
      return '${(speed * 0.621371).toStringAsFixed(1)} mph';
    }
    return '${speed.toStringAsFixed(1)} km/h';
  }

  static String _formatDuration(Duration duration) {
    final hours = duration.inHours;
    final minutes = duration.inMinutes.remainder(60);
    final seconds = duration.inSeconds.remainder(60);
    String pad(int value) => value.toString().padLeft(2, '0');
    return '${pad(hours)}:${pad(minutes)}:${pad(seconds)}';
  }
}

class _Ticker extends StatelessWidget {
  final String label;
  final String value;
  final bool compact;
  final bool fillWidth;

  const _Ticker({
    required this.label,
    required this.value,
    required this.compact,
    this.fillWidth = false,
  });

  @override
  Widget build(BuildContext context) {
    final width = _responsiveTileWidth(context, preferredColumns: 4);
    return SizedBox(
      width: fillWidth ? double.infinity : width.clamp(120, 260),
      child: Card(
        color: Theme.of(context).colorScheme.primaryContainer,
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 8 : 12,
            vertical: compact ? 6 : 10,
          ),
          child: Column(
            children: [
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  label,
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        fontSize: compact ? 11 : null,
                      ),
                ),
              ),
              SizedBox(height: compact ? 1 : 3),
              FittedBox(
                child: Text(
                  value,
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: compact ? 12 : null,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SatelliteSummary extends StatelessWidget {
  final bool compact;
  final GpsSessionState session;

  const _SatelliteSummary({
    required this.compact,
    required this.session,
  });

  @override
  Widget build(BuildContext context) {
    final counts = {'GPS': 0, 'GLONASS': 0, 'Other': 0, 'SBAS': 0};
    for (final satellite in session.satellites) {
      final key =
          counts.containsKey(satellite.system) ? satellite.system : 'Other';
      counts[key] = (counts[key] ?? 0) + 1;
    }
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: '${counts['GPS']} GPS, ',
            style: TextStyle(
              color: Colors.blue.shade700,
              fontWeight: FontWeight.w800,
            ),
          ),
          TextSpan(
            text: '${counts['GLONASS']} GLONASS, ',
            style: TextStyle(
              color: Colors.red.shade700,
              fontWeight: FontWeight.w800,
            ),
          ),
          TextSpan(
            text: '${counts['Other']} Other, ',
            style: TextStyle(
              color: Colors.green.shade700,
              fontWeight: FontWeight.w800,
            ),
          ),
          TextSpan(
            text: '${counts['SBAS']} SBAS',
            style: TextStyle(
              color: Colors.amber.shade800,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
      textAlign: TextAlign.center,
      style: TextStyle(fontSize: compact ? 12 : 14),
    );
  }
}

class _MapPanel extends StatefulWidget {
  final GpsSessionState session;
  final SubscriptionState subscription;
  const _MapPanel({
    required this.session,
    required this.subscription,
  });

  @override
  State<_MapPanel> createState() => _MapPanelState();
}

class _MapPanelState extends State<_MapPanel> {
  final MapController _mapController = MapController();
  final OfflineTileStore _tileStore = OfflineTileStore();
  bool _focusedInitialFix = false;
  bool _offlineMode = false;
  bool _downloadingTiles = false;
  String? _offlineTemplate;
  String? _offlineFallbackTile;
  String? _tileMessage;

  @override
  void initState() {
    super.initState();
    _scheduleInitialFocus();
    _loadOfflineTemplate();
  }

  @override
  void didUpdateWidget(covariant _MapPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_focusedInitialFix && widget.session.currentFix != null) {
      _scheduleInitialFocus();
    }
  }

  void _scheduleInitialFocus() {
    final fix = widget.session.currentFix;
    if (fix == null || _focusedInitialFix) return;
    _focusedInitialFix = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _mapController.move(LatLng(fix.latitudeDeg, fix.longitudeDeg), 16);
    });
  }

  void _recenter() {
    final fix = widget.session.currentFix;
    if (fix == null) return;
    _mapController.move(
      LatLng(fix.latitudeDeg, fix.longitudeDeg),
      math.max(_mapController.camera.zoom, 16),
    );
  }

  Future<void> _loadOfflineTemplate() async {
    if (kIsWeb) return;
    final template = await _tileStore.urlTemplate();
    final fallbackTile = await _tileStore.fallbackTilePath();
    if (!mounted) return;
    setState(() {
      _offlineTemplate = template;
      _offlineFallbackTile = fallbackTile;
    });
  }

  Future<void> _downloadRadiusTiles({
    required double latitude,
    required double longitude,
    required double radiusKm,
  }) async {
    if (_downloadingTiles) return;
    if (kIsWeb) {
      setState(() {
        _offlineMode = false;
        _tileMessage =
            'Offline map saving is available in the desktop app, not Chrome.';
      });
      return;
    }
    if (!MapTileSource.allowsOfflineDownload) {
      setState(() {
        _offlineMode = false;
        _tileMessage =
            'Offline tile saving needs a provider that allows downloads.';
      });
      return;
    }
    setState(() {
      _downloadingTiles = true;
      _tileMessage = 'Downloading map tiles...';
    });
    try {
      final result = await _tileStore.downloadRadius(
        latitude: latitude,
        longitude: longitude,
        radiusKm: radiusKm,
      );
      if (!mounted) return;
      final message = result.downloaded == 0 &&
              result.skipped == 0 &&
              result.failed > 0
          ? 'No offline tiles saved. The map provider may be blocking downloads.'
          : 'Offline map ready: ${result.downloaded} new, '
              '${result.skipped} existing, ${result.failed} failed.';
      setState(() {
        _downloadingTiles = false;
        _offlineMode = result.downloaded > 0 || result.skipped > 0;
        _tileMessage = message;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _downloadingTiles = false;
        _offlineMode = false;
        _tileMessage = 'Offline map save failed: $error';
      });
    }
  }

  void _handleSaveArea(LatLng center) {
    if (!widget.subscription.canSaveData) {
      setState(() {
        _tileMessage = 'Offline map saving requires Tier 1 or higher.';
      });
      return;
    }
    if (kIsWeb) {
      setState(() {
        _offlineMode = false;
        _tileMessage =
            'Offline map saving is available in the desktop app, not Chrome.';
      });
      return;
    }
    _promptTileRadius(center);
  }

  Future<void> _promptTileRadius(LatLng center) async {
    final request = await showDialog<_TileRadiusRequest>(
      context: context,
      builder: (_) => _TileRadiusDialog(center: center),
    );
    if (request == null) return;
    await _downloadRadiusTiles(
      latitude: request.latitude,
      longitude: request.longitude,
      radiusKm: request.radiusKm,
    );
  }

  @override
  void dispose() {
    _mapController.dispose();
    _tileStore.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final fix = widget.session.currentFix;
    final colors = Theme.of(context).colorScheme;
    final hasLocation = fix != null;
    final center = hasLocation
        ? LatLng(fix.latitudeDeg, fix.longitudeDeg)
        : const LatLng(28.6139, 77.2090);
    final path = widget.session.pathPoints
        .map((point) => LatLng(point.latitude, point.longitude))
        .toList(growable: false);

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Theme.of(context).dividerColor),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: Stack(
          children: [
            FlutterMap(
              mapController: _mapController,
              options: MapOptions(initialCenter: center, initialZoom: 15),
              children: [
                _tileLayer(),
                if (path.length > 1)
                  PolylineLayer(
                    polylines: [
                      Polyline(
                        points: path,
                        strokeWidth: 4,
                        color: Theme.of(context).colorScheme.primary,
                      ),
                    ],
                  ),
                if (hasLocation)
                  MarkerLayer(
                    markers: [
                      ..._pathMarkers(path),
                      Marker(
                        point: center,
                        width: 40,
                        height: 40,
                        child: const Icon(
                          Icons.location_on,
                          color: Colors.red,
                          size: 40,
                        ),
                      ),
                    ],
                  ),
                Align(
                  alignment: Alignment.bottomLeft,
                  child: ColoredBox(
                    color: colors.surface.withValues(alpha: 0.94),
                    child: Padding(
                      padding: const EdgeInsets.all(3),
                      child: Text(
                        'flutter_map | © ${MapTileSource.attribution}',
                        style: TextStyle(fontSize: 10, color: colors.onSurface),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            if (!hasLocation)
              const Center(
                child: Card(
                  child: Padding(
                    padding: EdgeInsets.all(8.0),
                    child: Text('Waiting for device GPS…'),
                  ),
                ),
              ),
            if (hasLocation)
              Positioned(
                right: 12,
                bottom: 12,
                child: FloatingActionButton.small(
                  heroTag: 'map-recenter',
                  tooltip: 'Focus current location',
                  onPressed: _recenter,
                  child: const Icon(Icons.my_location),
                ),
              ),
            Positioned(
              left: 12,
              top: 12,
              right: 12,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      SegmentedButton<bool>(
                        style: ButtonStyle(
                          backgroundColor: WidgetStateProperty.resolveWith(
                            (states) => states.contains(WidgetState.selected)
                                ? colors.primary
                                : colors.surface.withValues(alpha: 0.94),
                          ),
                          foregroundColor: WidgetStateProperty.resolveWith(
                            (states) => states.contains(WidgetState.selected)
                                ? colors.onPrimary
                                : colors.onSurface,
                          ),
                          iconColor: WidgetStateProperty.resolveWith(
                            (states) => states.contains(WidgetState.selected)
                                ? colors.onPrimary
                                : colors.primary,
                          ),
                          side: WidgetStatePropertyAll(
                            BorderSide(color: colors.outlineVariant),
                          ),
                        ),
                        segments: const [
                          ButtonSegment(
                            value: false,
                            icon: Icon(Icons.public),
                            label: Text('Online'),
                          ),
                          ButtonSegment(
                            value: true,
                            icon: Icon(Icons.download_done),
                            label: Text('Offline'),
                          ),
                        ],
                        selected: {_offlineMode},
                        onSelectionChanged: (selection) {
                          setState(() => _offlineMode = selection.first);
                        },
                      ),
                      Tooltip(
                        message: kIsWeb
                            ? 'Use the desktop app to save offline maps'
                            : MapTileSource.allowsOfflineDownload
                                ? 'Save offline map tiles'
                                : 'Offline tile saving needs a provider that allows downloads',
                        child: FilledButton.icon(
                          onPressed: _downloadingTiles ||
                                  !MapTileSource.allowsOfflineDownload ||
                                  !widget.subscription.canSaveData
                              ? null
                              : () => _handleSaveArea(center),
                          icon: _downloadingTiles
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child:
                                      CircularProgressIndicator(strokeWidth: 2),
                                )
                              : const Icon(Icons.download_for_offline),
                          label: const Text('Save Area'),
                        ),
                      ),
                    ],
                  ),
                  if (_tileMessage != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: colors.surface.withValues(alpha: 0.94),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 7),
                          child: Text(
                            _tileMessage!,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                color: colors.onSurface, fontSize: 12),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  TileLayer _tileLayer() {
    if (_offlineMode && _offlineTemplate != null) {
      return TileLayer(
        key: ValueKey('offline-$_offlineTemplate'),
        urlTemplate: _offlineTemplate,
        fallbackUrl: _offlineFallbackTile,
        tileProvider: FileTileProvider(),
        userAgentPackageName: 'com.skytrack.gps',
      );
    }

    return TileLayer(
      key: const ValueKey('online-default-map'),
      urlTemplate: MapTileSource.urlTemplate,
      subdomains: MapTileSource.subdomains,
      tileProvider: NetworkTileProvider(
        headers: {'User-Agent': MapTileSource.userAgent},
        silenceExceptions: true,
      ),
      userAgentPackageName: 'com.skytrack.gps',
    );
  }

  List<Marker> _pathMarkers(List<LatLng> path) {
    if (path.isEmpty) return const [];
    final indexes = <int>{0, path.length - 1};
    return indexes
        .map(
          (index) => Marker(
            point: path[index],
            width: 26,
            height: 26,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: Colors.white,
                shape: BoxShape.circle,
                border: Border.all(color: Colors.blue.shade800, width: 2),
              ),
              child: Icon(
                index == 0 ? Icons.flag_outlined : Icons.place_outlined,
                size: 15,
                color: Colors.blue.shade800,
              ),
            ),
          ),
        )
        .toList(growable: false);
  }
}

class _TileRadiusRequest {
  final double latitude;
  final double longitude;
  final double radiusKm;

  const _TileRadiusRequest({
    required this.latitude,
    required this.longitude,
    required this.radiusKm,
  });
}

class _TileRadiusDialog extends StatefulWidget {
  final LatLng center;

  const _TileRadiusDialog({required this.center});

  @override
  State<_TileRadiusDialog> createState() => _TileRadiusDialogState();
}

class _TileRadiusDialogState extends State<_TileRadiusDialog> {
  static const double _maxRadiusKm = 10;

  late final TextEditingController _latitudeController;
  late final TextEditingController _longitudeController;
  final TextEditingController _radiusController = TextEditingController(
    text: '2',
  );
  String? _error;

  @override
  void initState() {
    super.initState();
    _latitudeController = TextEditingController(
      text: widget.center.latitude.toStringAsFixed(6),
    );
    _longitudeController = TextEditingController(
      text: widget.center.longitude.toStringAsFixed(6),
    );
  }

  @override
  void dispose() {
    _latitudeController.dispose();
    _longitudeController.dispose();
    _radiusController.dispose();
    super.dispose();
  }

  void _submit() {
    final latitude = double.tryParse(_latitudeController.text.trim());
    final longitude = double.tryParse(_longitudeController.text.trim());
    final radiusKm = double.tryParse(_radiusController.text.trim());

    if (latitude == null ||
        latitude < -85.0511 ||
        latitude > 85.0511 ||
        longitude == null ||
        longitude < -180 ||
        longitude > 180 ||
        radiusKm == null ||
        radiusKm <= 0 ||
        radiusKm > _maxRadiusKm) {
      setState(() {
        _error =
            'Enter latitude -85.0511 to 85.0511, longitude -180 to 180, and radius up to $_maxRadiusKm km.';
      });
      return;
    }

    Navigator.of(context).pop(
      _TileRadiusRequest(
        latitude: latitude,
        longitude: longitude,
        radiusKm: radiusKm,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Save Offline Map Area'),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _latitudeController,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
                signed: true,
              ),
              decoration: const InputDecoration(
                labelText: 'Latitude',
                prefixIcon: Icon(Icons.location_searching),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _longitudeController,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
                signed: true,
              ),
              decoration: const InputDecoration(
                labelText: 'Longitude',
                prefixIcon: Icon(Icons.explore_outlined),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _radiusController,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(
                labelText: 'Radius',
                suffixText: 'km',
                prefixIcon: Icon(Icons.radio_button_unchecked),
              ),
              onSubmitted: (_) => _submit(),
            ),
            const SizedBox(height: 12),
            DecoratedBox(
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.secondaryContainer,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Padding(
                padding: const EdgeInsets.all(10),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.info_outline,
                      size: 18,
                      color: Theme.of(context).colorScheme.onSecondaryContainer,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Only the entered coordinate area is saved. Use a small radius for reliable offline maps.',
                        style: TextStyle(
                          color: Theme.of(
                            context,
                          ).colorScheme.onSecondaryContainer,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton.icon(
          onPressed: _submit,
          icon: const Icon(Icons.download_for_offline),
          label: const Text('Save'),
        ),
      ],
    );
  }
}

class _GpsStatusPanel extends ConsumerWidget {
  final GpsSessionState session;
  final bool compact;
  const _GpsStatusPanel({required this.session, required this.compact});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final needsSettings = session.gpsStatus == GpsStatus.serviceDisabled ||
        session.gpsStatus == GpsStatus.permissionDeniedForever;
    final canRetry = session.gpsStatus == GpsStatus.permissionDenied ||
        session.gpsStatus == GpsStatus.permissionDeniedForever ||
        session.gpsStatus == GpsStatus.serviceDisabled ||
        session.gpsStatus == GpsStatus.error ||
        session.gpsStatus == GpsStatus.idle;
    final color = session.gpsStatus == GpsStatus.receiving
        ? Colors.green
        : session.gpsStatus == GpsStatus.permissionDenied ||
                session.gpsStatus == GpsStatus.permissionDeniedForever ||
                session.gpsStatus == GpsStatus.error
            ? Colors.red
            : Colors.orange;

    return Card(
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 10 : 14,
          vertical: compact ? 6 : 10,
        ),
        child: Row(
          children: [
            Icon(
              session.gpsStatus == GpsStatus.receiving
                  ? Icons.gps_fixed
                  : Icons.gps_not_fixed,
              color: color,
              size: compact ? 20 : 24,
            ),
            SizedBox(width: compact ? 7 : 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _statusLabel(session),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: compact ? 12 : null,
                    ),
                  ),
                  if (session.statusMessage.isNotEmpty)
                    Text(
                      session.statusMessage,
                      maxLines: compact ? 1 : 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  Text(
                    _sourceDetails(session),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  if (session.savedLogPath?.isNotEmpty ?? false)
                    Text(
                      '${session.exportFormat.name.toUpperCase()}: '
                      '${session.savedLogPath}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                ],
              ),
            ),
            if (canRetry)
              TextButton(
                onPressed: () =>
                    ref.read(gpsSessionProvider.notifier).initializeGps(),
                child: const Text('Retry GPS'),
              ),
            if (needsSettings)
              TextButton(
                onPressed: () => ref
                    .read(gpsSessionProvider.notifier)
                    .openLocationSettings(),
                child: const Text('Settings'),
              ),
          ],
        ),
      ),
    );
  }

  String _statusLabel(GpsSessionState session) => switch (session.gpsStatus) {
        GpsStatus.idle => 'GPS not started',
        GpsStatus.requestingPermission => 'Requesting location permission',
        GpsStatus.permissionDenied => 'Location permission required',
        GpsStatus.permissionDeniedForever => 'Location permission blocked',
        GpsStatus.serviceDisabled => 'Location services disabled',
        GpsStatus.locating => 'Finding your location',
        GpsStatus.receiving => session.gnssSource == GnssSource.external
            ? 'External GNSS active'
            : 'Device GPS active',
        GpsStatus.error => 'GPS error',
      };

  String _sourceDetails(GpsSessionState session) {
    final fixMode = session.currentFix?.sourceMode;
    if (session.gnssSource == GnssSource.external) {
      final port = session.externalAddress.trim().isEmpty
          ? 'no port selected'
          : session.externalAddress.trim();
      return 'Source: external GNSS • ${session.externalConnection.name} • $port'
          '${fixMode == null ? '' : ' • mode: $fixMode'}';
    }
    return 'Source: device GPS${fixMode == null ? '' : ' • mode: $fixMode'}';
  }
}

class _ActionBar extends ConsumerWidget {
  final GpsSessionState session;
  final bool compact;

  const _ActionBar({required this.session, required this.compact});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final spacing = Responsive.elementSpacing(context);
    final subscription = ref.watch(subscriptionProvider);
    final cloud = ref.watch(cloudSyncProvider);
    final actions = [
      _BigActionButton(
        width: 0,
        compact: compact,
        icon: Icons.add_location,
        label: 'Add Waypoint',
        color: Colors.blue.shade800,
        onTap: () async {
          final added =
              await ref.read(gpsSessionProvider.notifier).addWaypoint();
          if (!context.mounted) return;
          if (!added) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('No valid location to add.')),
            );
            return;
          }
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(
              content: Text(subscription.canSaveData
                  ? 'Waypoint recorded.'
                  : 'Preview point added. No data saved.')));
        },
      ),
      _BigActionButton(
        width: 0,
        compact: compact,
        icon: session.isRecording
            ? (session.isPaused ? Icons.play_arrow : Icons.pause)
            : Icons.play_arrow,
        label: session.isRecording
            ? (session.isPaused ? 'Resume' : 'Pause')
            : 'Start Path',
        color: session.isRecording ? Colors.orange : Colors.green.shade700,
        onTap: () {
          if (!session.isRecording) {
            showDialog(
              context: context,
              builder: (_) => const StartPathDialog(),
            );
          } else {
            ref.read(gpsSessionProvider.notifier).togglePause();
          }
        },
      ),
      _BigActionButton(
        width: 0,
        compact: compact,
        icon: Icons.share,
        label: 'Share Location',
        color: Colors.blueGrey.shade700,
        onTap: () {
          final fix = ref.read(gpsSessionProvider).currentFix;
          if (fix == null) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('No valid GPS location yet.')),
            );
            return;
          }
          showMyLocationDialog(context, fix);
        },
      ),
      _BigActionButton(
        width: 0,
        compact: compact,
        icon: Icons.camera_alt_outlined,
        label: subscription.hasSnapshots ? 'Snapshot' : 'Snapshot · Tier 1',
        color: Colors.indigo.shade700,
        onTap: subscription.hasSnapshots
            ? () {
                final fix = ref.read(gpsSessionProvider).currentFix;
                if (fix == null) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('No valid GPS location yet.')),
                  );
                  return;
                }
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => GeotagCameraScreen(fix: fix),
                  ),
                );
              }
            : null,
      ),
      _BigActionButton(
        width: 0,
        compact: compact,
        icon: cloud.isSyncing ? Icons.sync : Icons.cloud_upload_outlined,
        label: cloud.isSyncing
            ? 'Syncing'
            : subscription.hasCloudSync
                ? 'Cloud Backup'
                : 'Cloud · Tier 3',
        color: Colors.teal.shade700,
        onTap: subscription.hasCloudSync && !cloud.isSyncing
            ? () async {
                final messenger = ScaffoldMessenger.of(context);
                try {
                  final result = await ref
                      .read(cloudSyncProvider.notifier)
                      .sync(storage: session.logStorage);
                  if (!context.mounted || result == null) return;
                  messenger.showSnackBar(
                    SnackBar(content: Text(result.message)),
                  );
                } catch (error) {
                  if (!context.mounted) return;
                  messenger.showSnackBar(
                    SnackBar(content: Text('Cloud sync failed: $error')),
                  );
                }
              }
            : null,
      ),
      if (session.isRecording)
        _BigActionButton(
          width: 0,
          compact: compact,
          icon: Icons.stop,
          label: 'Finish Path',
          color: Colors.red.shade700,
          onTap: () async {
            await ref.read(gpsSessionProvider.notifier).stopRecording();
            final latest = ref.read(gpsSessionProvider);
            final savedPath =
                await ref.read(gpsSessionProvider.notifier).saveLog();
            if (!context.mounted) return;
            await Navigator.push<void>(
              context,
              MaterialPageRoute(
                builder: (_) => PathSummaryScreen(
                  points: latest.pathPoints,
                  totalDistanceMeters: latest.totalDistance,
                  totalDuration: latest.totalDuration,
                  movementDuration: latest.movementDuration,
                  savedPath: savedPath,
                ),
              ),
            );
            if (!context.mounted) return;
            if (savedPath != null &&
                ref.read(gpsSessionProvider).savedLogPath == savedPath) {
              await ref.read(gpsSessionProvider.notifier).clearLog();
            }
          },
        ),
    ];
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns =
            _actionColumnCount(constraints.maxWidth, actions.length, spacing);
        final width =
            (constraints.maxWidth - spacing * (columns - 1)) / columns;
        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: [
            for (final action in actions) SizedBox(width: width, child: action),
          ],
        );
      },
    );
  }
}

class _MetricCard extends StatelessWidget {
  final String label, value;
  final bool compact;
  final int? columns;
  final bool fillWidth;
  const _MetricCard(
    this.label,
    this.value, {
    required this.compact,
    required this.columns,
    this.fillWidth = false,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final labelStyle = TextStyle(
      fontSize: compact ? 10.5 : 12,
      color: colors.onSurfaceVariant,
    );
    final valueStyle = TextStyle(
      fontWeight: FontWeight.bold,
      fontSize: compact ? 15 : 18,
      color: colors.primary,
    );
    return SizedBox(
      width: fillWidth
          ? double.infinity
          : _responsiveTileWidth(context, preferredColumns: columns),
      height: compact ? 52 : 86,
      child: Card(
        elevation: 1,
        color: colors.surfaceContainerHighest,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
          side: BorderSide(color: colors.outlineVariant),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              child:
                  Text(label, textAlign: TextAlign.center, style: labelStyle),
            ),
            SizedBox(height: compact ? 3 : 6),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                value,
                textAlign: TextAlign.center,
                style: valueStyle,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _BearingCard extends StatelessWidget {
  final double? heading;
  final String? error;
  final bool compact;
  final int? columns;
  final bool fillWidth;
  const _BearingCard(
    this.heading, {
    required this.error,
    required this.compact,
    required this.columns,
    this.fillWidth = false,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final valueColor = error == null ? colors.primary : colors.error;
    return SizedBox(
      width: fillWidth
          ? double.infinity
          : _responsiveTileWidth(context, preferredColumns: columns),
      height: compact ? 52 : 86,
      child: Card(
        elevation: 1,
        color: colors.surfaceContainerHighest,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
          side: BorderSide(color: colors.outlineVariant),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Transform.rotate(
              angle: (heading ?? 0) * math.pi / 180,
              child: Icon(
                Icons.navigation,
                color: valueColor,
                size: compact ? 22 : 28,
              ),
            ),
            SizedBox(width: compact ? 5 : 8),
            Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  "Bearing",
                  style: TextStyle(
                    fontSize: compact ? 10.5 : 12,
                    color: colors.onSurfaceVariant,
                  ),
                ),
                Text(
                  error == null
                      ? "${heading?.toStringAsFixed(1) ?? '--'}°"
                      : 'Error',
                  style: TextStyle(
                    fontSize: compact ? 15 : 18,
                    fontWeight: FontWeight.bold,
                    color: valueColor,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

double _responsiveTileWidth(
  BuildContext context, {
  int? preferredColumns,
  double min = 132,
  double max = 280,
}) {
  final spacing = Responsive.elementSpacing(context);
  final available = MediaQuery.sizeOf(context).width -
      Responsive.screenPadding(context).horizontal;
  final columns = preferredColumns ?? Responsive.dashboardColumns(context);
  final raw = (available - spacing * (columns - 1)) / columns;
  if (raw >= min) return raw.clamp(min, max);

  final reducedColumns = math.max(1, columns - 1);
  final reducedRaw =
      (available - spacing * (reducedColumns - 1)) / reducedColumns;
  return reducedRaw.clamp(0, max);
}

Widget _fixedRow({required List<Widget> children, required double spacing}) {
  return Row(
    children: [
      for (var index = 0; index < children.length; index++) ...[
        Expanded(child: children[index]),
        if (index != children.length - 1) SizedBox(width: spacing),
      ],
    ],
  );
}

int _actionColumnCount(double width, int count, double spacing) {
  return ((width + spacing) / (110 + spacing)).floor().clamp(1, count);
}

class _BigActionButton extends StatelessWidget {
  final double width;
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback? onTap;
  final bool compact;
  const _BigActionButton({
    required this.width,
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
    required this.compact,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      height: compact ? 38 : 58,
      child: FilledButton.icon(
        onPressed: onTap,
        style: FilledButton.styleFrom(
          backgroundColor: color,
          foregroundColor: Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 8 : 12,
            vertical: compact ? 6 : 10,
          ),
        ),
        icon: Icon(icon, size: compact ? 17 : 24),
        label: FittedBox(
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: compact ? 12 : null),
          ),
        ),
      ),
    );
  }
}
