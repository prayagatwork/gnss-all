import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/merge/merge_data_service.dart';
import 'gps_session_controller.dart';

class MergeDataScreen extends ConsumerStatefulWidget {
  const MergeDataScreen({super.key});

  @override
  ConsumerState<MergeDataScreen> createState() => _MergeDataScreenState();
}

class _MergeDataScreenState extends ConsumerState<MergeDataScreen> {
  final TextEditingController _gpsPathController = TextEditingController();
  final TextEditingController _sourcePathController = TextEditingController();
  final Set<MergeParameter> _parameters = {
    MergeParameter.timestamp,
    MergeParameter.latitude,
    MergeParameter.longitude,
    MergeParameter.altitude,
    MergeParameter.sourceMode,
  };
  Duration _tolerance = const Duration(minutes: 1);
  bool _merging = false;
  String? _status;

  @override
  void dispose() {
    _gpsPathController.dispose();
    _sourcePathController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(gpsSessionProvider);
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        _FilePathCard(
          step: '1',
          title: 'GPS TXT/CSV file',
          controller: _gpsPathController,
          hint: 'Paste the GPS log path',
          actionLabel:
              session.savedLogPath?.isNotEmpty ?? false ? 'Use Current' : null,
          onAction: session.savedLogPath?.isNotEmpty ?? false
              ? () => _gpsPathController.text = session.savedLogPath!
              : null,
        ),
        const SizedBox(height: 12),
        _FilePathCard(
          step: '2',
          title: 'FROG/source data file',
          controller: _sourcePathController,
          hint: 'Paste the source CSV/TXT path',
        ),
        const SizedBox(height: 18),
        _SectionCard(
          title: '3. Select GPS parameters to merge',
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final parameter in MergeParameter.values)
                FilterChip(
                  selected: _parameters.contains(parameter),
                  avatar: Icon(_iconFor(parameter), size: 18),
                  label: Text(_labelFor(parameter)),
                  onSelected: (selected) {
                    setState(() {
                      if (selected) {
                        _parameters.add(parameter);
                      } else if (_parameters.length > 1) {
                        _parameters.remove(parameter);
                      }
                    });
                  },
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _SectionCard(
          title: '4. Match records by time',
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final option in _toleranceOptions)
                ChoiceChip(
                  selected: _tolerance == option.duration,
                  label: Text(option.label),
                  onSelected: (_) {
                    setState(() => _tolerance = option.duration);
                  },
                ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        FilledButton.icon(
          onPressed: _merging ? null : _merge,
          icon: _merging
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.sync),
          label: Text(_merging ? 'Merging...' : 'Merge Data'),
          style: FilledButton.styleFrom(
            minimumSize: const Size(double.infinity, 50),
          ),
        ),
        if (_status != null) ...[
          const SizedBox(height: 14),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Text(
                _status!,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
          ),
        ],
      ],
    );
  }

  Future<void> _merge() async {
    final gpsPath = _gpsPathController.text.trim();
    final sourcePath = _sourcePathController.text.trim();
    if (gpsPath.isEmpty || sourcePath.isEmpty) {
      setState(() => _status = 'Enter both GPS and source file paths.');
      return;
    }

    setState(() {
      _merging = true;
      _status = 'Merging records by timestamp...';
    });
    try {
      final result = await MergeDataService.mergeFiles(
        gpsPath: gpsPath,
        sourcePath: sourcePath,
        tolerance: _tolerance,
        parameters: _parameters,
      );
      if (!mounted) return;
      setState(() {
        _status = 'Merged ${result.matchedRows}/${result.sourceRows} rows. '
            '${result.unmatchedRows} unmatched. Output: ${result.outputPath}';
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _status = 'Merge failed: $error');
    } finally {
      if (mounted) setState(() => _merging = false);
    }
  }

  IconData _iconFor(MergeParameter parameter) {
    switch (parameter) {
      case MergeParameter.timestamp:
        return Icons.schedule;
      case MergeParameter.latitude:
      case MergeParameter.longitude:
        return Icons.location_on_outlined;
      case MergeParameter.altitude:
        return Icons.terrain_outlined;
      case MergeParameter.speed:
        return Icons.speed_outlined;
      case MergeParameter.bearing:
        return Icons.explore_outlined;
      case MergeParameter.sourceMode:
        return Icons.satellite_alt_outlined;
    }
  }

  String _labelFor(MergeParameter parameter) {
    switch (parameter) {
      case MergeParameter.timestamp:
        return 'Timestamp';
      case MergeParameter.latitude:
        return 'Latitude';
      case MergeParameter.longitude:
        return 'Longitude';
      case MergeParameter.altitude:
        return 'Altitude';
      case MergeParameter.speed:
        return 'Speed';
      case MergeParameter.bearing:
        return 'Bearing';
      case MergeParameter.sourceMode:
        return 'Source Mode';
    }
  }
}

class _FilePathCard extends StatelessWidget {
  final String step;
  final String title;
  final TextEditingController controller;
  final String hint;
  final String? actionLabel;
  final VoidCallback? onAction;

  const _FilePathCard({
    required this.step,
    required this.title,
    required this.controller,
    required this.hint,
    this.actionLabel,
    this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    return _SectionCard(
      title: '$step. $title',
      child: TextField(
        controller: controller,
        decoration: InputDecoration(
          hintText: hint,
          prefixIcon: const Icon(Icons.description_outlined),
          suffixIcon: actionLabel == null
              ? null
              : TextButton(onPressed: onAction, child: Text(actionLabel!)),
          border: const OutlineInputBorder(),
        ),
      ),
    );
  }
}

class _SectionCard extends StatelessWidget {
  final String title;
  final Widget child;

  const _SectionCard({required this.title, required this.child});

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              title,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
            ),
            const SizedBox(height: 12),
            child,
          ],
        ),
      ),
    );
  }
}

class _ToleranceOption {
  final String label;
  final Duration duration;

  const _ToleranceOption(this.label, this.duration);
}

const _toleranceOptions = [
  _ToleranceOption('10 sec', Duration(seconds: 10)),
  _ToleranceOption('30 sec', Duration(seconds: 30)),
  _ToleranceOption('1 min', Duration(minutes: 1)),
  _ToleranceOption('2 min', Duration(minutes: 2)),
  _ToleranceOption('5 min', Duration(minutes: 5)),
  _ToleranceOption('10 min', Duration(minutes: 10)),
  _ToleranceOption('30 min', Duration(minutes: 30)),
  _ToleranceOption('1 hr', Duration(hours: 1)),
];
