import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:path/path.dart' as p;
import 'package:share_plus/share_plus.dart';

import '../data/logging/track_file_repository.dart';
import '../data/maps/map_tile_source.dart';
import '../domain/models/path_point.dart';
import '../domain/models/session_statistics.dart';
import 'gps_session_controller.dart';
import 'path_summary_screen.dart';
import 'subscription_controller.dart';
import 'subscription_screen.dart';
import 'google_track_map.dart';

class WaypointsTrackDataScreen extends ConsumerWidget {
  const WaypointsTrackDataScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(gpsSessionProvider);
    if (!ref.watch(subscriptionProvider).canSaveData) {
      return Scaffold(
          appBar: AppBar(title: const Text('Waypoints & Track Data')),
          body: Center(
              child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    const Text(
                        'Tier 1 or higher is required to save and export data. Live GNSS viewing remains available.'),
                    const SizedBox(height: 12),
                    FilledButton(
                        onPressed: () => Navigator.of(context).push(
                            MaterialPageRoute(
                                builder: (_) => const SubscriptionScreen())),
                        child: const Text('Subscriptions')),
                  ]))));
    }
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Waypoints & Track Data'),
          bottom: const TabBar(
            tabs: [
              Tab(text: 'WAYPOINTS'),
              Tab(text: 'TRACKS'),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            _WaypointTab(session: session),
            _TrackList(session: session),
          ],
        ),
      ),
    );
  }
}

class _WaypointTab extends StatefulWidget {
  final GpsSessionState session;

  const _WaypointTab({required this.session});

  @override
  State<_WaypointTab> createState() => _WaypointTabState();
}

class _WaypointTabState extends State<_WaypointTab> {
  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<TrackFileEntry>>(
      future: TrackFileRepository.listWaypointLogs(
        storage: widget.session.logStorage,
      ),
      builder: (context, snapshot) {
        final files = snapshot.data ?? const <TrackFileEntry>[];
        if (files.isEmpty) {
          return const _EmptyState(
            icon: Icons.add_location_alt_outlined,
            text: 'No TXT files recorded yet.',
          );
        }

        return ListView(
          padding: const EdgeInsets.all(12),
          children: [
            if (files.isNotEmpty) ...[
              _SectionTitle(
                title: 'Saved TXT Files',
                subtitle: '${files.length} files in local storage',
              ),
              for (final file in files)
                _WaypointFileTile(
                  file: file,
                  onChanged: () => setState(() {}),
                ),
            ],
          ],
        );
      },
    );
  }
}

class _WaypointFileTile extends StatelessWidget {
  final TrackFileEntry file;
  final VoidCallback onChanged;

  const _WaypointFileTile({required this.file, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        leading: Icon(
          Icons.description_outlined,
          size: 38,
          color: colors.primary,
        ),
        title: Text(
          file.name,
          style: TextStyle(
            color: colors.onSurface,
            fontSize: 16,
            fontWeight: FontWeight.w800,
          ),
        ),
        subtitle: Text(
          '${_formatDateTime(file.modifiedAt)} • ${_formatBytes(file.sizeBytes)}',
          style: TextStyle(
            color: colors.onSurfaceVariant,
            fontSize: 14.5,
            height: 1.35,
            fontWeight: FontWeight.w600,
          ),
        ),
        trailing: PopupMenuButton<_FileAction>(
          tooltip: 'File actions',
          onSelected: (action) => _handleAction(context, action),
          itemBuilder: (context) => const [
            PopupMenuItem(
              value: _FileAction.details,
              child: _ActionMenuTile(
                icon: Icons.info_outline,
                label: 'View Details',
              ),
            ),
            PopupMenuItem(
              value: _FileAction.map,
              child: _ActionMenuTile(
                icon: Icons.map_outlined,
                label: 'Show on Map',
              ),
            ),
            PopupMenuItem(
              value: _FileAction.share,
              child: _ActionMenuTile(
                icon: Icons.share_outlined,
                label: 'Share File',
              ),
            ),
            PopupMenuDivider(),
            PopupMenuItem(
              value: _FileAction.delete,
              child: _ActionMenuTile(
                icon: Icons.delete_outline,
                label: 'Delete',
                destructive: true,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _handleAction(BuildContext context, _FileAction action) async {
    switch (action) {
      case _FileAction.details:
      case _FileAction.map:
        final points = await TrackFileRepository.readWaypointLog(file.path);
        if (!context.mounted) return;
        if (points.isEmpty) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('This file has no readable points.')),
          );
          return;
        }
        final totalDistance = _totalDistance(points);
        final duration =
            points.last.timestamp.difference(points.first.timestamp);
        if (action == _FileAction.details) {
          Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => PathSummaryScreen(
                points: points,
                totalDistanceMeters: totalDistance,
                totalDuration: duration,
                movementDuration: duration,
              ),
            ),
          );
        } else {
          Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => _TrackMapScreen(points: points),
            ),
          );
        }
        return;
      case _FileAction.share:
        await SharePlus.instance.share(
          ShareParams(files: [XFile(file.path)], text: 'GNSS waypoint log'),
        );
        return;
      case _FileAction.delete:
        await File(file.path).delete();
        await TrackFileRepository.deleteCompanionExports(file.path);
        if (!context.mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('${file.name} deleted.')),
        );
        onChanged();
        return;
    }
  }
}

class _TrackList extends ConsumerStatefulWidget {
  final GpsSessionState session;

  const _TrackList({required this.session});

  @override
  ConsumerState<_TrackList> createState() => _TrackListState();
}

class _TrackListState extends ConsumerState<_TrackList> {
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return FutureBuilder<List<TrackFileEntry>>(
      future: TrackFileRepository.listTrackExports(
        storage: widget.session.logStorage,
      ),
      builder: (context, snapshot) {
        final files = snapshot.data ?? const <TrackFileEntry>[];
        if (widget.session.pathPoints.isEmpty && files.isEmpty) {
          return const _EmptyState(
            icon: Icons.route_outlined,
            text: 'Record a path to create KML and KPZ track data.',
          );
        }

        final statistics = SessionStatistics.fromPoints(
          widget.session.pathPoints,
          trackDistanceMeters: widget.session.totalDistance,
          totalDurationOverride: widget.session.totalDuration,
          movementDurationOverride: widget.session.movementDuration,
        );
        return ListView(
          padding: const EdgeInsets.all(12),
          children: [
            if (widget.session.pathPoints.isNotEmpty)
              Card(
                clipBehavior: Clip.antiAlias,
                child: ListTile(
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  leading: Icon(Icons.route, size: 42, color: colors.primary),
                  title: Text(
                    'Current Track',
                    style: TextStyle(
                      color: colors.onSurface,
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  subtitle: Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      '${_formatDateTime(widget.session.pathPoints.first.timestamp)}\n'
                      '${_formatDistance(widget.session.totalDistance)} • '
                      '${statistics.pointCount} points',
                      style: TextStyle(
                        color: colors.onSurfaceVariant,
                        fontSize: 14.5,
                        height: 1.35,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  trailing: PopupMenuButton<_TrackAction>(
                    tooltip: 'Track actions',
                    onSelected: (action) => _handleAction(context, action),
                    itemBuilder: (context) => const [
                      PopupMenuItem(
                        value: _TrackAction.details,
                        child: _ActionMenuTile(
                          icon: Icons.info_outline,
                          label: 'View Details',
                        ),
                      ),
                      PopupMenuItem(
                        value: _TrackAction.map,
                        child: _ActionMenuTile(
                          icon: Icons.map_outlined,
                          label: 'Show on Map',
                        ),
                      ),
                      PopupMenuItem(
                        value: _TrackAction.share,
                        child: _ActionMenuTile(
                          icon: Icons.share_outlined,
                          label: 'Share File',
                        ),
                      ),
                      PopupMenuDivider(),
                      PopupMenuItem(
                        value: _TrackAction.delete,
                        child: _ActionMenuTile(
                          icon: Icons.delete_outline,
                          label: 'Delete',
                          destructive: true,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            if (files.isNotEmpty) ...[
              const SizedBox(height: 8),
              _SectionTitle(
                title: 'Saved Track Files',
                subtitle: '${files.length} KML/KPZ files',
              ),
              for (final file in files)
                _TrackExportTile(
                  file: file,
                  onChanged: () => setState(() {}),
                ),
            ],
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                'Files are saved in local storage.',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            ),
          ],
        );
      },
    );
  }

  Future<void> _handleAction(
    BuildContext context,
    _TrackAction action,
  ) async {
    switch (action) {
      case _TrackAction.details:
        Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => PathSummaryScreen(
              points: widget.session.pathPoints,
              totalDistanceMeters: widget.session.totalDistance,
              totalDuration: widget.session.totalDuration,
              movementDuration: widget.session.movementDuration,
            ),
          ),
        );
        return;
      case _TrackAction.map:
        Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => _TrackMapScreen(points: widget.session.pathPoints),
          ),
        );
        return;
      case _TrackAction.share:
        final path = await ref
            .read(gpsSessionProvider.notifier)
            .trackExportPathForSharing();
        if (!context.mounted) return;
        if (path == null) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('No track export is available to share.'),
            ),
          );
          return;
        }
        await SharePlus.instance.share(
          ShareParams(
            files: [XFile(path)],
            text: 'GNSS track export',
          ),
        );
        return;
      case _TrackAction.delete:
        await ref.read(gpsSessionProvider.notifier).clearLog();
        if (!context.mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Current track deleted.')),
        );
        setState(() {});
        return;
    }
  }
}

class _TrackExportTile extends StatelessWidget {
  final TrackFileEntry file;
  final VoidCallback onChanged;

  const _TrackExportTile({required this.file, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final extension =
        p.extension(file.path).toUpperCase().replaceFirst('.', '');
    final colors = Theme.of(context).colorScheme;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        leading: CircleAvatar(
          backgroundColor: colors.primaryContainer,
          foregroundColor: colors.onPrimaryContainer,
          child: Text(
            extension,
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
        ),
        title: Text(
          file.name,
          style: TextStyle(
            color: colors.onSurface,
            fontSize: 16,
            fontWeight: FontWeight.w800,
          ),
        ),
        subtitle: Text(
          '${_formatDateTime(file.modifiedAt)} • ${_formatBytes(file.sizeBytes)}',
          style: TextStyle(
            color: colors.onSurfaceVariant,
            fontSize: 14.5,
            height: 1.35,
            fontWeight: FontWeight.w600,
          ),
        ),
        trailing: PopupMenuButton<_ExportAction>(
          tooltip: 'Export actions',
          onSelected: (action) => _handleAction(context, action),
          itemBuilder: (context) => const [
            PopupMenuItem(
              value: _ExportAction.share,
              child: _ActionMenuTile(
                icon: Icons.share_outlined,
                label: 'Share File',
              ),
            ),
            PopupMenuDivider(),
            PopupMenuItem(
              value: _ExportAction.delete,
              child: _ActionMenuTile(
                icon: Icons.delete_outline,
                label: 'Delete',
                destructive: true,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _handleAction(BuildContext context, _ExportAction action) async {
    switch (action) {
      case _ExportAction.share:
        await SharePlus.instance.share(
          ShareParams(files: [XFile(file.path)], text: 'GNSS track export'),
        );
        return;
      case _ExportAction.delete:
        await File(file.path).delete();
        if (!context.mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('${file.name} deleted.')),
        );
        onChanged();
        return;
    }
  }
}

class _SectionTitle extends StatelessWidget {
  final String title;
  final String subtitle;

  const _SectionTitle({required this.title, required this.subtitle});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 4, 4, 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    color: colors.onSurface,
                    fontWeight: FontWeight.w700,
                  ),
            ),
          ),
          Text(
            subtitle,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                  fontWeight: FontWeight.w700,
                ),
          ),
        ],
      ),
    );
  }
}

class _ActionMenuTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool destructive;

  const _ActionMenuTile({
    required this.icon,
    required this.label,
    this.destructive = false,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final color = destructive ? colors.error : colors.onSurface;
    return ListTile(
      leading: Icon(icon, color: color),
      title: Text(
        label,
        style: TextStyle(
          color: color,
          fontWeight: FontWeight.w800,
        ),
      ),
      contentPadding: EdgeInsets.zero,
      dense: true,
      visualDensity: VisualDensity.compact,
    );
  }
}

class _EmptyState extends StatelessWidget {
  final IconData icon;
  final String text;

  const _EmptyState({required this.icon, required this.text});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 54, color: Theme.of(context).colorScheme.primary),
            const SizedBox(height: 14),
            Text(text, textAlign: TextAlign.center),
          ],
        ),
      ),
    );
  }
}

enum _TrackAction { details, map, share, delete }

enum _FileAction { details, map, share, delete }

enum _ExportAction { share, delete }

class _TrackMapScreen extends ConsumerWidget {
  final List<PathPoint> points;

  const _TrackMapScreen({required this.points});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final latLngs = points
        .map((point) => LatLng(point.latitude, point.longitude))
        .toList(growable: false);
    final center =
        latLngs.isEmpty ? const LatLng(28.6139, 77.2090) : latLngs.last;

    return Scaffold(
      appBar: AppBar(title: const Text('Track Map')),
      body: ref.watch(subscriptionProvider).hasGoogleMaps
          ? GoogleTrackMap(points: points)
          : FlutterMap(
              options: MapOptions(initialCenter: center, initialZoom: 16),
              children: [
                TileLayer(
                  urlTemplate: MapTileSource.urlTemplate,
                  subdomains: MapTileSource.subdomains,
                  tileProvider: NetworkTileProvider(
                    headers: {'User-Agent': MapTileSource.userAgent},
                    silenceExceptions: true,
                  ),
                  userAgentPackageName: 'com.skytrack.gps',
                ),
                if (latLngs.length > 1)
                  PolylineLayer(
                    polylines: [
                      Polyline(
                        points: latLngs,
                        strokeWidth: 4,
                        color: Theme.of(context).colorScheme.primary,
                      ),
                    ],
                  ),
                MarkerLayer(markers: _markers(context, latLngs)),
                const SimpleAttributionWidget(
                  source: Text(MapTileSource.attribution),
                  alignment: Alignment.bottomLeft,
                ),
              ],
            ),
    );
  }

  List<Marker> _markers(BuildContext context, List<LatLng> latLngs) {
    final colors = Theme.of(context).colorScheme;
    return [
      for (var index = 0; index < latLngs.length; index++)
        Marker(
          point: latLngs[index],
          width: 38,
          height: 38,
          child: Tooltip(
            message: 'Waypoint ${index + 1}',
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: colors.primary,
                shape: BoxShape.circle,
                border: Border.all(color: colors.surface, width: 2),
              ),
              child: Center(
                child: Text(
                  '${index + 1}',
                  style: TextStyle(
                    color: colors.onPrimary,
                    fontWeight: FontWeight.bold,
                    fontSize: index < 99 ? 13 : 10,
                  ),
                ),
              ),
            ),
          ),
        ),
    ];
  }
}

String _formatDateTime(DateTime value) {
  final local = value.toLocal();
  String pad(int number) => number.toString().padLeft(2, '0');
  return '${local.year}-${pad(local.month)}-${pad(local.day)} '
      '${pad(local.hour)}:${pad(local.minute)}';
}

String _formatDistance(double meters) => meters >= 1000
    ? '${(meters / 1000).toStringAsFixed(2)} km'
    : '${meters.toStringAsFixed(1)} m';

String _formatBytes(int bytes) {
  if (bytes >= 1024 * 1024) {
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
  if (bytes >= 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
  return '$bytes B';
}

double _totalDistance(List<PathPoint> points) {
  if (points.length < 2) return 0;
  const distance = Distance();
  var total = 0.0;
  for (var i = 1; i < points.length; i++) {
    total += distance.as(
      LengthUnit.Meter,
      LatLng(points[i - 1].latitude, points[i - 1].longitude),
      LatLng(points[i].latitude, points[i].longitude),
    );
  }
  return total;
}
