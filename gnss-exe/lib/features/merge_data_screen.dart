import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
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
  final TextEditingController _outputPathController = TextEditingController();
  final Set<MergeParameter> _parameters = {
    MergeParameter.timestamp,
    MergeParameter.latitude,
    MergeParameter.longitude,
    MergeParameter.altitude,
    MergeParameter.sourceMode,
  };
  Duration _tolerance = const Duration(minutes: 1);
  MergeMatchMode _matchMode = MergeMatchMode.nearest;
  FrogFileInfo? _frogInfo;
  String? _frogInfoError;
  int _frogInfoRequest = 0;
  bool _merging = false;
  String? _status;

  @override
  void dispose() {
    _gpsPathController.dispose();
    _sourcePathController.dispose();
    _outputPathController.dispose();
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
          onBrowse: () => _browseFile(_gpsPathController),
        ),
        const SizedBox(height: 12),
        _FilePathCard(
          step: '2',
          title: 'FROG/source data file',
          controller: _sourcePathController,
          hint: 'Paste the .frog, CSV, or TXT source path',
          onBrowse: () => _browseFile(_sourcePathController),
          onChanged: _inspectSourceFile,
          footer: _FrogInfoLine(info: _frogInfo, error: _frogInfoError),
        ),
        const SizedBox(height: 12),
        _SectionCard(
          title: '3. Select GPS parameters to merge',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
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
              const SizedBox(height: 8),
              Text(
                'Only Latitude / Longitude / Altitude are stored inside the .frog; the others are written to the log CSV.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _SectionCard(
          title: '4. Match records by time',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final option in _toleranceOptions)
                    ChoiceChip(
                      selected: _tolerance == option.duration,
                      label: Text(option.label),
                      onSelected: _isBelowMinimumWindow(option.duration)
                          ? null
                          : (_) {
                              setState(() => _tolerance = option.duration);
                            },
                    ),
                ],
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<MergeMatchMode>(
                initialValue: _matchMode,
                decoration: const InputDecoration(
                  labelText: 'Match method',
                  border: OutlineInputBorder(),
                ),
                items: const [
                  DropdownMenuItem(
                    value: MergeMatchMode.nearest,
                    child: Text('Nearest GPS fix'),
                  ),
                  DropdownMenuItem(
                    value: MergeMatchMode.mean,
                    child: Text('Average of fixes in window'),
                  ),
                ],
                onChanged: (value) {
                  if (value == null) return;
                  setState(() => _matchMode = value);
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _FilePathCard(
          step: 'Output',
          title: 'Output folder',
          controller: _outputPathController,
          hint: 'Optional: paste or browse where merged files will be stored',
          onBrowse: () => _browseDirectory(_outputPathController),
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
    final outputPath = _outputPathController.text.trim();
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
        matchMode: _matchMode,
        outputDirectory: outputPath.isEmpty ? null : outputPath,
      );
      if (!mounted) return;
      setState(() {
        final sidecars = [
          if (result.rawCsvPath != null) 'Raw CSV: ${result.rawCsvPath}',
          if (result.dataCsvPath != null) 'Data CSV: ${result.dataCsvPath}',
        ].join('\n');
        _status = 'Merged ${result.matchedRows}/${result.sourceRows} rows. '
            '${result.unmatchedRows} unmatched.\n'
            'Output: ${result.outputPath}'
            '${sidecars.isEmpty ? '' : '\n$sidecars'}';
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _status = 'Merge failed: $error');
    } finally {
      if (mounted) setState(() => _merging = false);
    }
  }

  Future<void> _browseFile(TextEditingController controller) async {
    final files = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['frog', 'csv', 'txt'],
      dialogTitle: 'Choose data file',
    );
    final path = files.isEmpty ? null : files.single.path;
    if (path == null) return;
    setState(() => controller.text = path);
    if (controller == _sourcePathController) {
      _inspectSourceFile(path);
    }
  }

  Future<void> _browseDirectory(TextEditingController controller) async {
    final path = await FilePicker.getDirectoryPath(
      dialogTitle: 'Choose merge output folder',
      initialDirectory:
          controller.text.trim().isEmpty ? null : controller.text.trim(),
    );
    if (path == null) return;
    setState(() => controller.text = path);
  }

  Future<void> _inspectSourceFile(String value) async {
    final request = ++_frogInfoRequest;
    final path = _cleanPath(value);
    if (!path.toLowerCase().endsWith('.frog')) {
      setState(() {
        _frogInfo = null;
        _frogInfoError = null;
      });
      return;
    }

    try {
      final info = await MergeDataService.inspectFrogFile(path);
      if (!mounted || request != _frogInfoRequest) return;
      setState(() {
        _frogInfo = info;
        _frogInfoError = null;
        final suggested = Duration(seconds: info.suggestedToleranceSeconds);
        if (_tolerance < suggested) _tolerance = suggested;
      });
    } catch (error) {
      if (!mounted || request != _frogInfoRequest) return;
      setState(() {
        _frogInfo = null;
        _frogInfoError = 'Cannot read FROG: $error';
      });
    }
  }

  bool _isBelowMinimumWindow(Duration duration) {
    final info = _frogInfo;
    if (info == null) return false;
    return duration.inSeconds < info.suggestedToleranceSeconds;
  }

  String _cleanPath(String value) {
    return value.trim().replaceAll(RegExp(r'''^['"]|['"]$'''), '');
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
  final VoidCallback? onBrowse;
  final ValueChanged<String>? onChanged;
  final Widget? footer;

  const _FilePathCard({
    required this.step,
    required this.title,
    required this.controller,
    required this.hint,
    this.actionLabel,
    this.onAction,
    this.onBrowse,
    this.onChanged,
    this.footer,
  });

  @override
  Widget build(BuildContext context) {
    return _SectionCard(
      title: '$step. $title',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: controller,
            onChanged: onChanged,
            decoration: InputDecoration(
              hintText: hint,
              prefixIcon: const Icon(Icons.description_outlined),
              suffixIcon: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (actionLabel != null)
                    TextButton(onPressed: onAction, child: Text(actionLabel!)),
                  IconButton(
                    tooltip: 'Browse',
                    onPressed: onBrowse,
                    icon: const Icon(Icons.folder_open_outlined),
                  ),
                ],
              ),
              border: const OutlineInputBorder(),
            ),
          ),
          if (footer != null) ...[
            const SizedBox(height: 8),
            footer!,
          ],
        ],
      ),
    );
  }
}

class _FrogInfoLine extends StatelessWidget {
  final FrogFileInfo? info;
  final String? error;

  const _FrogInfoLine({required this.info, required this.error});

  @override
  Widget build(BuildContext context) {
    final error = this.error;
    if (error != null) {
      return Text(
        error,
        style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: Theme.of(context).colorScheme.error,
              fontWeight: FontWeight.w700,
            ),
      );
    }

    final info = this.info;
    if (info == null) return const SizedBox.shrink();
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: '${info.records}',
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
          TextSpan(
            text:
                ' records, ${_formatIstDateTime(info.firstTimestamp)} to ${_formatIstTime(info.lastTimestamp)} IST, interval ',
          ),
          TextSpan(
            text: '${_formatSeconds(info.intervalSeconds)} s',
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
          const TextSpan(text: ' -> suggested minimum window '),
          TextSpan(
            text: '${info.suggestedToleranceSeconds} s',
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
        ],
      ),
      style: Theme.of(context).textTheme.bodySmall,
    );
  }

  static String _formatIstDateTime(DateTime timestamp) {
    final ist = timestamp.toUtc().add(const Duration(hours: 5, minutes: 30));
    String pad(int value) => value.toString().padLeft(2, '0');
    return '${ist.year}-${pad(ist.month)}-${pad(ist.day)} '
        '${pad(ist.hour)}:${pad(ist.minute)}:${pad(ist.second)}';
  }

  static String _formatIstTime(DateTime timestamp) {
    final ist = timestamp.toUtc().add(const Duration(hours: 5, minutes: 30));
    String pad(int value) => value.toString().padLeft(2, '0');
    return '${pad(ist.hour)}:${pad(ist.minute)}:${pad(ist.second)}';
  }

  static String _formatSeconds(double seconds) {
    if (seconds == seconds.roundToDouble()) return seconds.toStringAsFixed(0);
    return seconds.toStringAsFixed(2);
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
  _ToleranceOption('1 sec', Duration(seconds: 1)),
  _ToleranceOption('10 sec', Duration(seconds: 10)),
  _ToleranceOption('30 sec', Duration(seconds: 30)),
  _ToleranceOption('1 min', Duration(minutes: 1)),
  _ToleranceOption('5 min', Duration(minutes: 5)),
  _ToleranceOption('10 min', Duration(minutes: 10)),
  _ToleranceOption('30 min', Duration(minutes: 30)),
  _ToleranceOption('1 hr', Duration(hours: 1)),
];
