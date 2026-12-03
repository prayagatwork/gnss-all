import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/models/path_point.dart';
import '../domain/models/session_statistics.dart';
import 'gps_session_controller.dart';
import 'subscription_controller.dart';

class PathSummaryScreen extends ConsumerStatefulWidget {
  final List<PathPoint> points;
  final double totalDistanceMeters;
  final Duration totalDuration;
  final Duration movementDuration;
  final String? savedPath;

  const PathSummaryScreen({
    super.key,
    required this.points,
    required this.totalDistanceMeters,
    required this.totalDuration,
    required this.movementDuration,
    this.savedPath,
  });

  @override
  ConsumerState<PathSummaryScreen> createState() => _PathSummaryScreenState();
}

class _PathSummaryScreenState extends ConsumerState<PathSummaryScreen> {
  final _nameController = TextEditingController(text: 'DIST 01');
  bool _closePolygon = false;

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final canSave = ref.watch(subscriptionProvider).canSaveData;
    final points = widget.points;
    final first = points.isEmpty ? null : points.first.timestamp;
    final statistics = SessionStatistics.fromPoints(
      points,
      trackDistanceMeters: widget.totalDistanceMeters,
      totalDurationOverride: widget.totalDuration,
      movementDurationOverride: widget.movementDuration,
    );
    final altitudes = points
        .map((point) => point.altitude)
        .whereType<double>()
        .toList(growable: false);
    final maxAltitude =
        altitudes.isEmpty ? null : altitudes.reduce((a, b) => a > b ? a : b);

    return Scaffold(
      appBar: AppBar(title: const Text('Finish Path')),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: CustomScrollView(
                slivers: [
                  SliverToBoxAdapter(
                      child: Column(children: [
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        children: [
                          TextField(
                            controller: _nameController,
                            decoration: const InputDecoration(
                              labelText: 'Path Name',
                              border: OutlineInputBorder(),
                            ),
                          ),
                          const SizedBox(height: 16),
                          _statRow('Start Time:', _formatDateTime(first)),
                          _statRow(
                            'Distance:',
                            '${widget.totalDistanceMeters.toStringAsFixed(2)} m',
                          ),
                          _statRow(
                            'Max Altitude:',
                            maxAltitude == null
                                ? '--'
                                : '${maxAltitude.toStringAsFixed(2)} m',
                          ),
                          _statRow('Points:', '${statistics.pointCount}'),
                          _statRow(
                            'Min Speed:',
                            _formatSpeed(statistics.minimumSpeedKmh),
                          ),
                          _statRow(
                            'Max Speed:',
                            _formatSpeed(statistics.maximumSpeedKmh),
                          ),
                          _statRow(
                            'Avg Speed:',
                            _formatSpeed(statistics.averageSpeedKmh),
                          ),
                          _statRow(
                            'Total Duration:',
                            _formatDuration(statistics.totalDuration),
                          ),
                          _statRow(
                            'Movement Duration:',
                            _formatDuration(statistics.movementDuration),
                          ),
                          _statRow(
                            'Avg Moving Speed:',
                            _formatSpeed(statistics.averageMovingSpeedKmh),
                          ),
                          CheckboxListTile(
                            title: const Text(
                                'Enclose the lines to form a polygon'),
                            value: _closePolygon,
                            onChanged: (value) =>
                                setState(() => _closePolygon = value ?? false),
                            controlAffinity: ListTileControlAffinity.leading,
                          ),
                        ],
                      ),
                    ),
                    const Divider(),
                    const Text(
                      'Select Point(s)',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ])),
                  if (points.isEmpty)
                    const SliverToBoxAdapter(
                        child: Padding(
                            padding: EdgeInsets.all(24),
                            child: Center(
                                child: Text('No path points recorded.'))))
                  else
                    SliverList.builder(
                      itemCount:
                          _closePolygon ? points.length + 1 : points.length,
                      itemBuilder: (context, index) {
                        final point = index == points.length
                            ? points.first
                            : points[index];
                        final label = index == points.length
                            ? '${index + 1}. Close polygon'
                            : '${index + 1}. ${_formatClock(point.timestamp)}';
                        return ListTile(
                          leading: const Checkbox(value: true, onChanged: null),
                          title: Text(label),
                          subtitle: Text(
                            '${point.latitude.toStringAsFixed(6)}, '
                            '${point.longitude.toStringAsFixed(6)} | '
                            '${point.altitude?.toStringAsFixed(2) ?? '--'} m',
                          ),
                          dense: true,
                        );
                      },
                    ),
                ],
              ),
            ),
            const Divider(),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('Cancel'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () async {
                        await ref.read(gpsSessionProvider.notifier).clearLog();
                        if (!context.mounted) return;
                        Navigator.pop(context);
                      },
                      child: const Text('Clear'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: ElevatedButton(
                      onPressed: points.isEmpty ||
                              (!canSave && widget.savedPath == null)
                          ? null
                          : () async {
                              final alreadySavedPath = widget.savedPath;
                              if (alreadySavedPath != null) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text('Saved to $alreadySavedPath'),
                                  ),
                                );
                                Navigator.pop(context);
                                return;
                              }
                              final path = await ref
                                  .read(gpsSessionProvider.notifier)
                                  .saveLog();
                              if (!context.mounted) return;
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    path == null
                                        ? 'No recorded path to save.'
                                        : 'Saved to $path',
                                  ),
                                ),
                              );
                              Navigator.pop(context);
                            },
                      child: Text(widget.savedPath == null
                          ? canSave
                              ? 'Save'
                              : 'Tier 1 required'
                          : 'Done'),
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

  Widget _statRow(String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          children: [
            Text(label),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                value,
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
      );

  String _formatDateTime(DateTime? dt) {
    if (dt == null) return '--';
    final local = dt.toLocal();
    String p(int value) => value.toString().padLeft(2, '0');
    return '${local.year}-${p(local.month)}-${p(local.day)} '
        '${p(local.hour)}:${p(local.minute)}:${p(local.second)}';
  }

  String _formatClock(DateTime dt) {
    final local = dt.toLocal();
    String p(int value) => value.toString().padLeft(2, '0');
    return '${p(local.hour)}:${p(local.minute)}:${p(local.second)}';
  }

  String _formatSpeed(double? speed) =>
      speed == null ? '--' : '${speed.toStringAsFixed(2)} km/h';

  String _formatDuration(Duration duration) {
    final hours = duration.inHours;
    final minutes = duration.inMinutes.remainder(60);
    final seconds = duration.inSeconds.remainder(60);
    String p(int value) => value.toString().padLeft(2, '0');
    return '${p(hours)}:${p(minutes)}:${p(seconds)}';
  }
}
