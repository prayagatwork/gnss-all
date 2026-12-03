import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../domain/models/satellite_reading.dart';
import '../domain/models/path_point.dart';
import 'gps_session_controller.dart';

class SatelliteScreen extends ConsumerStatefulWidget {
  const SatelliteScreen({super.key});

  @override
  ConsumerState<SatelliteScreen> createState() => _SatelliteScreenState();
}

class _SatelliteScreenState extends ConsumerState<SatelliteScreen> {
  bool _showSkyplot = false;

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(gpsSessionProvider);
    final satellites = session.satellites;
    final counts = _satelliteCounts(satellites);
    return SafeArea(
      child: LayoutBuilder(
        builder: (context, constraints) => Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
              child: SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: false, label: Text('Satellites')),
                  ButtonSegment(value: true, label: Text('Skyplot')),
                ],
                selected: {_showSkyplot},
                onSelectionChanged: (value) {
                  setState(() => _showSkyplot = value.first);
                },
              ),
            ),
            if (_showSkyplot)
              Expanded(
                child: _SkyplotPanel(
                  satellites: satellites,
                  counts: counts,
                ),
              )
            else ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
                child: _CountGrid(counts: counts),
              ),
              Expanded(
                child: Card(
                  margin: const EdgeInsets.fromLTRB(12, 6, 12, 10),
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    children: [
                      _SatelliteSourceBanner(session: session),
                      const _SatelliteHeader(),
                      Expanded(
                        child: satellites.isEmpty
                            ? const _EmptySatelliteState()
                            : ListView.separated(
                                itemCount: satellites.length,
                                separatorBuilder: (_, __) =>
                                    const Divider(height: 1),
                                itemBuilder: (context, index) => _SatelliteRow(
                                  satellite: satellites[index],
                                ),
                              ),
                      ),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: EdgeInsets.only(
                  left: 16,
                  right: 16,
                  bottom: constraints.maxHeight < 620 ? 8 : 16,
                ),
                child: Text(
                  'Tap a row to see details',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _CountGrid extends StatelessWidget {
  final Map<String, int> counts;

  const _CountGrid({required this.counts});

  @override
  Widget build(BuildContext context) {
    final items = [
      _CountItem('GPS', counts['GPS'] ?? 0, Colors.blue.shade700),
      _CountItem('GLONASS', counts['GLONASS'] ?? 0, Colors.red.shade700),
      _CountItem('Other', counts['Other'] ?? 0, Colors.green.shade700),
      _CountItem('SBAS', counts['SBAS'] ?? 0, Colors.amber.shade800),
    ];
    return Row(
      children: [
        for (var index = 0; index < items.length; index++) ...[
          Expanded(child: items[index]),
          if (index != items.length - 1) const SizedBox(width: 8),
        ],
      ],
    );
  }
}

class _CountItem extends StatelessWidget {
  final String label;
  final int count;
  final Color color;

  const _CountItem(this.label, this.count, this.color);

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
        child: Column(
          children: [
            Text(
              '$count',
              style: TextStyle(
                color: color,
                fontWeight: FontWeight.w800,
                fontSize: 20,
              ),
            ),
            Text(
              label,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: color,
                fontWeight: FontWeight.w700,
                fontSize: 11,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SatelliteHeader extends StatelessWidget {
  const _SatelliteHeader();

  @override
  Widget build(BuildContext context) {
    return Container(
      color: Theme.of(context).colorScheme.primary,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: const Row(
        children: [
          _HeaderCell('PRN', flex: 12),
          _HeaderCell('SYSTEM', flex: 22),
          _HeaderCell('ELEVATION', flex: 18),
          _HeaderCell('AZIMUTH', flex: 18),
          _HeaderCell('SNR', flex: 12),
          _HeaderCell('STATUS', flex: 18),
        ],
      ),
    );
  }
}

class _SatelliteSourceBanner extends StatelessWidget {
  final GpsSessionState session;

  const _SatelliteSourceBanner({required this.session});

  @override
  Widget build(BuildContext context) {
    final liveExternal = session.satellites.any(
      (satellite) => satellite.source == SatelliteReadingSource.externalNmea,
    );
    final message = liveExternal
        ? 'Live external receiver NMEA satellite data'
        : session.satellites.isEmpty
            ? 'Waiting for satellite data from GPS or external receiver'
            : 'Live device GNSS satellite status';
    return Container(
      color: Theme.of(context).colorScheme.secondaryContainer,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Row(
        children: [
          Icon(
            liveExternal
                ? Icons.sensors_outlined
                : Icons.satellite_alt_outlined,
            size: 18,
            color: Theme.of(context).colorScheme.onSecondaryContainer,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSecondaryContainer,
                fontWeight: FontWeight.w700,
                fontSize: 12,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _EmptySatelliteState extends StatelessWidget {
  const _EmptySatelliteState();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Text(
          'Waiting for live receiver satellites. Enable precise location for device GNSS, or connect an external receiver sending GSV/GSA. Data older than 10 seconds is cleared.',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodyMedium,
        ),
      ),
    );
  }
}

class _HeaderCell extends StatelessWidget {
  final String label;
  final int flex;

  const _HeaderCell(this.label, {required this.flex});

  @override
  Widget build(BuildContext context) {
    return Expanded(
      flex: flex,
      child: Text(
        label,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 11,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}

class _SatelliteRow extends StatelessWidget {
  final SatelliteReading satellite;

  const _SatelliteRow({required this.satellite});

  @override
  Widget build(BuildContext context) {
    final color = _systemColor(satellite.system);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                'PRN ${satellite.prn}: ${satellite.system}, SNR ${satellite.snr}',
              ),
            ),
          );
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              _BodyCell(satellite.prn, flex: 12, color: color),
              _BodyCell(satellite.system, flex: 22, color: color),
              _BodyCell(
                  satellite.elevationDeg == null
                      ? '--'
                      : '${satellite.elevationDeg}°',
                  flex: 18),
              _BodyCell(
                  satellite.azimuthDeg == null
                      ? '--'
                      : '${satellite.azimuthDeg}°',
                  flex: 18),
              _BodyCell(
                satellite.snr == 0 ? '--' : '${satellite.snr}',
                flex: 12,
              ),
              Expanded(
                flex: 18,
                child: Icon(
                  satellite.snr >= 30
                      ? Icons.signal_cellular_alt
                      : satellite.snr >= 18
                          ? Icons.signal_cellular_alt_2_bar
                          : Icons.signal_cellular_connected_no_internet_0_bar,
                  color: satellite.usedInFix
                      ? Colors.green
                      : satellite.snr >= 18
                          ? Colors.amber.shade700
                          : Colors.grey,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BodyCell extends StatelessWidget {
  final String text;
  final int flex;
  final Color? color;

  const _BodyCell(this.text, {required this.flex, this.color});

  @override
  Widget build(BuildContext context) {
    return Expanded(
      flex: flex,
      child: Text(
        text,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: color ?? Theme.of(context).colorScheme.onSurface,
          fontSize: 12,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _SkyplotPanel extends StatelessWidget {
  final List<SatelliteReading> satellites;
  final Map<String, int> counts;

  const _SkyplotPanel({
    required this.satellites,
    required this.counts,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.maxWidth < constraints.maxHeight
            ? constraints.maxWidth
            : constraints.maxHeight;
        return Column(
          children: [
            Expanded(
              child: Center(
                child: SizedBox.square(
                  dimension: size.clamp(240, 460).toDouble(),
                  child: CustomPaint(
                    painter: _SkyplotPainter(
                      satellites: satellites,
                      textColor: Theme.of(context).colorScheme.onSurface,
                    ),
                  ),
                ),
              ),
            ),
            _SatelliteLegend(counts: counts),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 14),
              child: _SignalStatus(satellites: satellites),
            ),
          ],
        );
      },
    );
  }
}

class _SatelliteLegend extends StatelessWidget {
  final Map<String, int> counts;

  const _SatelliteLegend({required this.counts});

  @override
  Widget build(BuildContext context) {
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: '${counts['GPS'] ?? 0} GPS, ',
            style: TextStyle(
              color: Colors.blue.shade700,
              fontWeight: FontWeight.w800,
            ),
          ),
          TextSpan(
            text: '${counts['GLONASS'] ?? 0} GLONASS, ',
            style: TextStyle(
              color: Colors.red.shade700,
              fontWeight: FontWeight.w800,
            ),
          ),
          TextSpan(
            text: '${counts['Other'] ?? 0} Other, ',
            style: TextStyle(
              color: Colors.green.shade700,
              fontWeight: FontWeight.w800,
            ),
          ),
          TextSpan(
            text: '${counts['SBAS'] ?? 0} SBAS',
            style: TextStyle(
              color: Colors.amber.shade800,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
      textAlign: TextAlign.center,
    );
  }
}

class _SignalStatus extends StatelessWidget {
  final List<SatelliteReading> satellites;

  const _SignalStatus({required this.satellites});

  @override
  Widget build(BuildContext context) {
    final hasExternal = satellites.any(
      (satellite) => satellite.source == SatelliteReadingSource.externalNmea,
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.primaryContainer,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.satellite_alt_outlined,
              color: Theme.of(context).colorScheme.primary,
              size: 18,
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                hasExternal
                    ? 'Live skyplot from external GNSS receiver'
                    : satellites.isEmpty
                        ? 'Waiting for satellite data'
                        : 'Live skyplot from device GNSS status',
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: Theme.of(context).colorScheme.primary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class StatisticsScreen extends ConsumerStatefulWidget {
  const StatisticsScreen({super.key});

  @override
  ConsumerState<StatisticsScreen> createState() => _StatisticsScreenState();
}

class _StatisticsScreenState extends ConsumerState<StatisticsScreen> {
  bool _distanceAxis = true;
  bool _showElevation = false;

  Future<void> _shareExport(BuildContext context, String extension) async {
    final path = await ref
        .read(gpsSessionProvider.notifier)
        .trackExportPathForSharing(extension: extension);
    if (!context.mounted) return;
    if (path == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Record a track before exporting.')),
      );
      return;
    }
    await SharePlus.instance.share(
      ShareParams(files: [XFile(path)], text: 'GNSS $extension export'),
    );
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(gpsSessionProvider);
    return SafeArea(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
            child: SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: false, label: Text('Speed Plot')),
                ButtonSegment(value: true, label: Text('Elevation Plot')),
              ],
              selected: {_showElevation},
              onSelectionChanged: (value) {
                setState(() => _showElevation = value.first);
              },
            ),
          ),
          Expanded(
            child: _StatisticsPanel(
              session: session,
              distanceAxis: _distanceAxis,
              showElevation: _showElevation,
              onExport: (extension) => _shareExport(context, extension),
              onAxisChanged: (value) {
                setState(() => _distanceAxis = value);
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _StatisticsPanel extends StatelessWidget {
  final GpsSessionState session;
  final bool distanceAxis;
  final bool showElevation;
  final ValueChanged<bool> onAxisChanged;
  final ValueChanged<String> onExport;

  const _StatisticsPanel({
    required this.session,
    required this.distanceAxis,
    required this.showElevation,
    required this.onAxisChanged,
    required this.onExport,
  });

  @override
  Widget build(BuildContext context) {
    final speeds = session.pathPoints
        .map((point) => point.speed ?? 0)
        .toList(growable: false);
    final elevations = session.pathPoints
        .map((point) => point.altitude ?? 0)
        .toList(growable: false);
    final points = session.pathPoints.length;
    final distanceKm = session.totalDistance / 1000;
    final maxSpeed =
        speeds.isEmpty ? 0 : speeds.reduce((a, b) => a > b ? a : b);
    final minSpeed =
        speeds.isEmpty ? 0 : speeds.reduce((a, b) => a < b ? a : b);
    final avgSpeed =
        speeds.isEmpty ? 0 : speeds.reduce((a, b) => a + b) / speeds.length;
    final altitudes = elevations.where((value) => value != 0).toList();
    final maxAltitude =
        altitudes.isEmpty ? 0 : altitudes.reduce((a, b) => a > b ? a : b);
    final minAltitude =
        altitudes.isEmpty ? 0 : altitudes.reduce((a, b) => a < b ? a : b);
    final xLabels = _chartLabels(
      session.pathPoints,
      distanceAxis,
      session.totalDistance,
    );

    final metrics = <Widget>[
      _StatTile('Points', '$points', Icons.adjust),
      _StatTile(
        'Track length',
        '${distanceKm.toStringAsFixed(2)} km',
        Icons.route_outlined,
      ),
      _StatTile(
        'Max speed',
        '${maxSpeed.toStringAsFixed(1)} km/h',
        Icons.speed,
      ),
      _StatTile(
        'Min speed',
        '${minSpeed.toStringAsFixed(1)} km/h',
        Icons.speed_outlined,
      ),
      _StatTile(
        'Avg speed',
        '${avgSpeed.toStringAsFixed(1)} km/h',
        Icons.query_stats,
      ),
      _StatTile(
        'Record duration',
        _formatDuration(session.totalDuration),
        Icons.timer_outlined,
      ),
      _StatTile(
        'Alt diff',
        '${(maxAltitude - minAltitude).toStringAsFixed(0)} m',
        Icons.height,
      ),
      _StatTile(
        'Max altitude',
        '${maxAltitude.toStringAsFixed(0)} m',
        Icons.terrain_outlined,
      ),
      _StatTile(
        'Min altitude',
        '${minAltitude.toStringAsFixed(0)} m',
        Icons.landscape_outlined,
      ),
      _StatTile(
        'Vertical distance',
        '${(maxAltitude - minAltitude).abs().toStringAsFixed(0)} m',
        Icons.swap_vert,
      ),
    ];
    final chart = _ChartCard(
      title: showElevation ? 'Elevation Plot' : 'Speed Plot',
      color: showElevation ? Colors.green.shade700 : Colors.blue.shade700,
      values: showElevation ? elevations : speeds,
      xLabels: xLabels,
      unit: showElevation ? 'm' : 'km/h',
      distanceAxis: distanceAxis,
      onAxisChanged: onAxisChanged,
    );
    final exportButtonStyle = OutlinedButton.styleFrom(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      iconSize: 18,
      textStyle: Theme.of(context).textTheme.labelLarge?.copyWith(fontSize: 12),
    );
    final exports = Row(
      children: [
        Expanded(
          child: OutlinedButton.icon(
            style: exportButtonStyle,
            onPressed: () => onExport('kml'),
            icon: const Icon(Icons.file_download_outlined),
            label: const Text('KML'),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: OutlinedButton.icon(
            style: exportButtonStyle,
            onPressed: () => onExport('kpz'),
            icon: const Icon(Icons.file_download_outlined),
            label: const Text('KPZ'),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: OutlinedButton.icon(
            style: exportButtonStyle,
            onPressed: () => onExport('txt'),
            icon: const Icon(Icons.file_download_outlined),
            label: const Text('TXT'),
          ),
        ),
      ],
    );

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final landscape = constraints.maxWidth >= 600 &&
              constraints.maxWidth > constraints.maxHeight * 1.5;
          final plotAndExports = Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: chart),
              const SizedBox(height: 4),
              SizedBox(
                height: constraints.maxHeight < 320 ? 36 : 48,
                child: exports,
              ),
            ],
          );
          if (landscape) {
            return Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  width: constraints.maxWidth * 0.34,
                  child: _StatisticsMetrics(columns: 2, children: metrics),
                ),
                const SizedBox(width: 8),
                Expanded(child: plotAndExports),
              ],
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                height: math.min(216, constraints.maxHeight * 0.4),
                child: _StatisticsMetrics(
                  columns: constraints.maxWidth >= 600 ? 5 : 3,
                  children: metrics,
                ),
              ),
              const SizedBox(height: 8),
              Expanded(child: plotAndExports),
            ],
          );
        },
      ),
    );
  }
}

class _StatisticsMetrics extends StatelessWidget {
  final int columns;
  final List<Widget> children;

  const _StatisticsMetrics({required this.columns, required this.children});

  @override
  Widget build(BuildContext context) {
    final rows = (children.length / columns).ceil();
    return Column(
      children: [
        for (var row = 0; row < rows; row++) ...[
          if (row > 0) const SizedBox(height: 4),
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var column = 0; column < columns; column++) ...[
                  if (column > 0) const SizedBox(width: 4),
                  Expanded(
                    child: row * columns + column < children.length
                        ? children[row * columns + column]
                        : const SizedBox.shrink(),
                  ),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _StatTile extends StatelessWidget {
  final String label;
  final String value;
  final IconData icon;

  const _StatTile(this.label, this.value, this.icon);

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: '$label: $value',
      child: Card(
        margin: EdgeInsets.zero,
        child: LayoutBuilder(builder: (context, constraints) {
          final compact =
              constraints.maxHeight < 60 || constraints.maxWidth < 140;
          return Padding(
            padding:
                EdgeInsets.symmetric(horizontal: 6, vertical: compact ? 1 : 8),
            child: Row(
              children: [
                if (!compact) ...[
                  Icon(icon, color: Theme.of(context).colorScheme.primary),
                  const SizedBox(width: 8),
                ],
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              fontSize: compact ? 10 : 12,
                              height: 1.1,
                            ),
                      ),
                      Text(
                        value,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: compact ? 13 : 16,
                            height: 1.1,
                            fontWeight: FontWeight.w800),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
        }),
      ),
    );
  }
}

class _ChartCard extends StatefulWidget {
  final String title;
  final Color color;
  final List<double> values;
  final List<String> xLabels;
  final String unit;
  final bool distanceAxis;
  final ValueChanged<bool> onAxisChanged;

  const _ChartCard({
    required this.title,
    required this.color,
    required this.values,
    required this.xLabels,
    required this.unit,
    required this.distanceAxis,
    required this.onAxisChanged,
  });

  @override
  State<_ChartCard> createState() => _ChartCardState();
}

class _ChartCardState extends State<_ChartCard> {
  final GlobalKey _chartKey = GlobalKey();

  Future<void> _downloadPlot() async {
    final renderObject = _chartKey.currentContext?.findRenderObject();
    if (renderObject is! RenderRepaintBoundary) return;
    final image = await renderObject.toImage(pixelRatio: 3);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    if (bytes == null || !mounted) return;
    final title = widget.title.toLowerCase().replaceAll(' ', '_');
    await SharePlus.instance.share(
      ShareParams(
        files: [
          XFile.fromData(
            bytes.buffer.asUint8List(),
            name: '$title.png',
            mimeType: 'image/png',
          ),
        ],
        text: '${widget.title} PNG',
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: SegmentedButton<bool>(
                      style: ButtonStyle(
                        visualDensity: VisualDensity.compact,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        padding: const WidgetStatePropertyAll(
                            EdgeInsets.symmetric(horizontal: 8)),
                        textStyle: WidgetStatePropertyAll(
                          Theme.of(context)
                              .textTheme
                              .labelLarge
                              ?.copyWith(fontSize: 12),
                        ),
                      ),
                      segments: const [
                        ButtonSegment(value: true, label: Text('Distance')),
                        ButtonSegment(value: false, label: Text('Time'))
                      ],
                      selected: {widget.distanceAxis},
                      onSelectionChanged: (value) =>
                          widget.onAxisChanged(value.first),
                    ),
                  ),
                ),
                IconButton(
                    constraints:
                        const BoxConstraints.tightFor(width: 36, height: 36),
                    padding: const EdgeInsets.all(4),
                    tooltip: 'Download plot',
                    onPressed: _downloadPlot,
                    icon: const Icon(Icons.download_outlined)),
              ],
            ),
            const SizedBox(height: 4),
            Expanded(
              child: RepaintBoundary(
                key: _chartKey,
                child: ColoredBox(
                  color: Theme.of(context).colorScheme.surface,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(
                        child: CustomPaint(
                          painter: _LineChartPainter(
                            values: widget.values,
                            xTickCount: widget.xLabels.length,
                            color: widget.color,
                            unit: widget.unit,
                            textStyle:
                                Theme.of(context).textTheme.bodySmall!.copyWith(
                                      color: Theme.of(context)
                                          .colorScheme
                                          .onSurfaceVariant,
                                      fontSize: 10,
                                    ),
                          ),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.only(
                          left: _LineChartPainter.leftInset,
                          right: _LineChartPainter.rightInset,
                        ),
                        child: Row(
                          children: [
                            for (var i = 0; i < widget.xLabels.length; i++)
                              Expanded(
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  alignment: i == 0
                                      ? Alignment.centerLeft
                                      : i == widget.xLabels.length - 1
                                          ? Alignment.centerRight
                                          : Alignment.center,
                                  child: Text(
                                    widget.xLabels[i],
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    textAlign: i == 0
                                        ? TextAlign.left
                                        : i == widget.xLabels.length - 1
                                            ? TextAlign.right
                                            : TextAlign.center,
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: Theme.of(context)
                                          .colorScheme
                                          .onSurfaceVariant,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.only(top: 6, bottom: 4),
                        child: Text(
                          widget.distanceAxis
                              ? 'Distance (m / km)'
                              : 'Time (local)',
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.labelMedium,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SkyplotPainter extends CustomPainter {
  final List<SatelliteReading> satellites;
  final Color textColor;

  _SkyplotPainter({required this.satellites, required this.textColor});

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.shortestSide / 2 - 28;
    final gridPaint = Paint()
      ..color = Colors.grey.shade300
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    final axisPaint = Paint()
      ..color = Colors.grey.shade400
      ..strokeWidth = 1;

    for (final factor in [1.0, 0.66, 0.33]) {
      canvas.drawCircle(center, radius * factor, gridPaint);
    }
    canvas.drawLine(
      Offset(center.dx, center.dy - radius),
      Offset(center.dx, center.dy + radius),
      axisPaint,
    );
    canvas.drawLine(
      Offset(center.dx - radius, center.dy),
      Offset(center.dx + radius, center.dy),
      axisPaint,
    );

    _drawText(canvas, 'N', Offset(center.dx - 5, center.dy - radius - 23));
    _drawText(canvas, 'S', Offset(center.dx - 5, center.dy + radius + 9));
    _drawText(canvas, 'W', Offset(center.dx - radius - 23, center.dy - 8));
    _drawText(canvas, 'E', Offset(center.dx + radius + 11, center.dy - 8));

    final northPaint = Paint()..color = Colors.red.shade700;
    final pointer = Path()
      ..moveTo(size.width - 30, 18)
      ..lineTo(size.width - 22, 46)
      ..lineTo(size.width - 30, 39)
      ..lineTo(size.width - 38, 46)
      ..close();
    canvas.drawPath(pointer, northPaint);
    _drawText(canvas, 'N', Offset(size.width - 35, 50), color: Colors.red);

    for (final satellite in satellites) {
      final azimuth = satellite.azimuthDeg;
      final elevation = satellite.elevationDeg;
      if (azimuth == null || elevation == null) continue;
      final angle = (azimuth - 90) * math.pi / 180;
      final distance = radius * (1 - elevation / 90);
      final point = Offset(
        center.dx + distance * math.cos(angle),
        center.dy + distance * math.sin(angle),
      );
      final paint = Paint()..color = _systemColor(satellite.system);
      canvas.drawCircle(point, 12, paint);
      _drawText(
        canvas,
        satellite.prn,
        point.translate(-7, -7),
        color: Colors.white,
        size: 10,
      );
    }
  }

  void _drawText(
    Canvas canvas,
    String text,
    Offset offset, {
    Color? color,
    double size = 13,
  }) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: color ?? textColor,
          fontSize: size,
          fontWeight: FontWeight.w800,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    painter.paint(canvas, offset);
  }

  @override
  bool shouldRepaint(covariant _SkyplotPainter oldDelegate) {
    return oldDelegate.satellites != satellites ||
        oldDelegate.textColor != textColor;
  }
}

class _LineChartPainter extends CustomPainter {
  static const leftInset = 48.0;
  static const rightInset = 8.0;

  final List<double> values;
  final int xTickCount;
  final Color color;
  final String unit;
  final TextStyle textStyle;

  _LineChartPainter({
    required this.values,
    required this.xTickCount,
    required this.color,
    required this.unit,
    required this.textStyle,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final chart = Rect.fromLTRB(
      leftInset,
      12,
      size.width - rightInset,
      size.height - 6,
    );
    final axisPaint = Paint()
      ..color = textStyle.color!
      ..strokeWidth = 1;
    canvas.drawLine(chart.bottomLeft, chart.bottomRight, axisPaint);
    canvas.drawLine(chart.topLeft, chart.bottomLeft, axisPaint);
    for (var i = 0; i < xTickCount; i++) {
      final x = chart.left +
          (xTickCount > 1 ? chart.width * i / (xTickCount - 1) : 0);
      canvas.drawLine(
        Offset(x, chart.bottom),
        Offset(x, chart.bottom + 4),
        axisPaint,
      );
    }

    final max = values.isEmpty ? 0.0 : values.reduce((a, b) => a > b ? a : b);
    final min = values.isEmpty ? 0.0 : values.reduce((a, b) => a < b ? a : b);
    final range = (max - min).abs() < 0.01 ? 1 : max - min;
    final path = Path();
    for (var i = 0; i < values.length; i++) {
      final x = chart.left +
          (values.length > 1 ? chart.width * i / (values.length - 1) : 0);
      final y = chart.bottom - ((values[i] - min) / range * chart.height);
      if (values.length == 1) {
        canvas.drawCircle(Offset(x, y), 3, Paint()..color = color);
      }
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
    _drawText(canvas, '${max.toStringAsFixed(0)} $unit', const Offset(0, 4));
    _drawText(
      canvas,
      '${min.toStringAsFixed(0)} $unit',
      Offset(0, chart.bottom - 8),
    );
  }

  void _drawText(
    Canvas canvas,
    String text,
    Offset offset, {
    double maxWidth = leftInset - 4,
  }) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: textStyle,
      ),
      maxLines: 1,
      ellipsis: '…',
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: maxWidth);
    painter.paint(canvas, offset);
  }

  @override
  bool shouldRepaint(covariant _LineChartPainter oldDelegate) {
    return oldDelegate.values != values ||
        oldDelegate.xTickCount != xTickCount ||
        oldDelegate.color != color ||
        oldDelegate.unit != unit ||
        oldDelegate.textStyle != textStyle;
  }
}

List<String> _chartLabels(
  List<PathPoint> points,
  bool distanceAxis,
  double totalDistanceMeters,
) {
  if (distanceAxis) {
    String formatDistance(double meters) => meters >= 1000
        ? '${(meters / 1000).toStringAsFixed(1)} km'
        : '${meters.toStringAsFixed(0)} m';
    return [
      '0 m',
      if (points.length > 2) formatDistance(totalDistanceMeters / 2),
      if (points.length > 1) formatDistance(totalDistanceMeters),
    ];
  }
  if (points.isEmpty) return const ['--:--:--'];
  String formatTime(DateTime value) {
    final local = value.toLocal();
    String pad(int number) => number.toString().padLeft(2, '0');
    return '${pad(local.hour)}:${pad(local.minute)}:${pad(local.second)}';
  }

  return [
    formatTime(points.first.timestamp),
    if (points.length > 2) formatTime(points[points.length ~/ 2].timestamp),
    if (points.length > 1) formatTime(points.last.timestamp),
  ];
}

Map<String, int> _satelliteCounts(List<SatelliteReading> satellites) {
  final counts = {'GPS': 0, 'GLONASS': 0, 'Other': 0, 'SBAS': 0};
  for (final satellite in satellites) {
    final key =
        counts.containsKey(satellite.system) ? satellite.system : 'Other';
    counts[key] = (counts[key] ?? 0) + 1;
  }
  return counts;
}

Color _systemColor(String system) {
  return switch (system) {
    'GPS' => Colors.blue.shade700,
    'GLONASS' => Colors.red.shade700,
    'Galileo' ||
    'BeiDou' ||
    'QZSS' ||
    'Mixed' ||
    'Other' =>
      Colors.green.shade700,
    _ => Colors.amber.shade800,
  };
}

String _formatDuration(Duration duration) {
  final hours = duration.inHours;
  final minutes = duration.inMinutes.remainder(60);
  final seconds = duration.inSeconds.remainder(60);
  String pad(int value) => value.toString().padLeft(2, '0');
  return '${pad(hours)}:${pad(minutes)}:${pad(seconds)}';
}
