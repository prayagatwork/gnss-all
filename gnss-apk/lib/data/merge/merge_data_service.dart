import 'dart:io';

enum MergeParameter {
  timestamp('gps_timestamp'),
  latitude('gps_latitude'),
  longitude('gps_longitude'),
  altitude('gps_altitude_m'),
  speed('gps_speed_kmh'),
  bearing('gps_bearing_deg'),
  sourceMode('gps_source_mode');

  final String outputColumn;

  const MergeParameter(this.outputColumn);
}

class MergeResult {
  final String outputPath;
  final int sourceRows;
  final int matchedRows;
  final int unmatchedRows;

  const MergeResult({
    required this.outputPath,
    required this.sourceRows,
    required this.matchedRows,
    required this.unmatchedRows,
  });
}

class MergeDataService {
  static Future<MergeResult> mergeFiles({
    required String gpsPath,
    required String sourcePath,
    required Duration tolerance,
    required Set<MergeParameter> parameters,
  }) async {
    final gpsRecords = await _readRecords(gpsPath);
    final sourceRecords = await _readRecords(sourcePath);
    if (gpsRecords.isEmpty) {
      throw const FormatException('GPS file has no readable timestamp rows.');
    }
    if (sourceRecords.isEmpty) {
      throw const FormatException(
          'Source file has no readable timestamp rows.');
    }

    gpsRecords.sort((a, b) => a.timestamp.compareTo(b.timestamp));

    final sourceHeader = sourceRecords.first.values.keys.toList();
    final outputHeader = [
      ...sourceHeader,
      for (final parameter in parameters) parameter.outputColumn,
      'merge_time_delta_ms',
    ];

    var matched = 0;
    final outputRows = <List<String>>[outputHeader];
    for (final source in sourceRecords) {
      final gps = _nearestGps(source.timestamp, gpsRecords, tolerance);
      if (gps != null) matched++;
      outputRows.add([
        for (final column in sourceHeader) source.values[column] ?? '',
        for (final parameter in parameters) _gpsValue(gps, parameter),
        gps == null
            ? ''
            : source.timestamp
                .difference(gps.timestamp)
                .inMilliseconds
                .abs()
                .toString(),
      ]);
    }

    final outputPath = _outputPath(sourcePath);
    await File(outputPath).writeAsString(
      outputRows.map(_toCsvLine).join('\n'),
      flush: true,
    );

    return MergeResult(
      outputPath: outputPath,
      sourceRows: sourceRecords.length,
      matchedRows: matched,
      unmatchedRows: sourceRecords.length - matched,
    );
  }

  static Future<List<_TimedRecord>> _readRecords(String path) async {
    final file = File(path.trim());
    if (!await file.exists()) {
      throw FileSystemException('File not found', path);
    }

    final lines = await file.readAsLines();
    final nonEmpty = lines.where((line) => line.trim().isNotEmpty).toList();
    if (nonEmpty.length < 2) return const [];

    final separator = _detectSeparator(nonEmpty.first);
    final header = _splitDelimited(nonEmpty.first, separator)
        .map((value) => value.trim())
        .toList(growable: false);
    final timestampIndex = _timestampIndex(header);
    final dateIndex = _dateIndex(header);
    final timeIndex = _timeIndex(header);
    if (timestampIndex == null && dateIndex == null) {
      throw FormatException('No timestamp column found in $path.');
    }

    final records = <_TimedRecord>[];
    for (final line in nonEmpty.skip(1)) {
      final values = _splitDelimited(line, separator);
      final timestamp = _recordTimestamp(
        values,
        timestampIndex: timestampIndex,
        dateIndex: dateIndex,
        timeIndex: timeIndex,
      );
      if (timestamp == null) continue;
      records.add(
        _TimedRecord(
          timestamp: timestamp,
          values: {
            for (var index = 0; index < header.length; index++)
              header[index]: index < values.length ? values[index].trim() : '',
          },
        ),
      );
    }
    return records;
  }

  static String _gpsValue(_TimedRecord? record, MergeParameter parameter) {
    if (record == null) return '';
    switch (parameter) {
      case MergeParameter.timestamp:
        return record.timestamp.toIso8601String();
      case MergeParameter.latitude:
        return _first(record, const ['latitude', 'lat']);
      case MergeParameter.longitude:
        return _first(record, const ['longitude', 'lon', 'lng']);
      case MergeParameter.altitude:
        return _first(record, const ['altitude_m', 'altitude', 'alt']);
      case MergeParameter.speed:
        return _first(record, const ['speed_kmh', 'speed']);
      case MergeParameter.bearing:
        return _first(record, const ['bearing_deg', 'bearing', 'heading']);
      case MergeParameter.sourceMode:
        return _first(record, const ['source_mode', 'mode', 'source']);
    }
  }

  static String _first(_TimedRecord record, List<String> candidates) {
    final normalized = {
      for (final entry in record.values.entries)
        _normalizeColumn(entry.key): entry.value,
    };
    for (final candidate in candidates) {
      final value = normalized[_normalizeColumn(candidate)];
      if (value != null) return value;
    }
    return '';
  }

  static _TimedRecord? _nearestGps(
    DateTime timestamp,
    List<_TimedRecord> records,
    Duration tolerance,
  ) {
    _TimedRecord? best;
    Duration? bestDelta;
    for (final record in records) {
      final delta = timestamp.difference(record.timestamp).abs();
      if (bestDelta == null || delta < bestDelta) {
        best = record;
        bestDelta = delta;
      }
      if (record.timestamp.isAfter(timestamp) && delta > tolerance) break;
    }
    return bestDelta != null && bestDelta <= tolerance ? best : null;
  }

  static int? _timestampIndex(List<String> header) {
    for (var index = 0; index < header.length; index++) {
      final column = _normalizeColumn(header[index]);
      if (column == 'timestamp' ||
          column == 'time' ||
          column == 'datetime' ||
          column == 'date_time') {
        return index;
      }
    }
    return null;
  }

  static int? _dateIndex(List<String> header) {
    for (var index = 0; index < header.length; index++) {
      final column = _normalizeColumn(header[index]);
      if (column == 'date') return index;
    }
    return null;
  }

  static int? _timeIndex(List<String> header) {
    for (var index = 0; index < header.length; index++) {
      final column = _normalizeColumn(header[index]);
      if (column == 'time') return index;
    }
    return null;
  }

  static DateTime? _recordTimestamp(
    List<String> values, {
    required int? timestampIndex,
    required int? dateIndex,
    required int? timeIndex,
  }) {
    if (timestampIndex != null && values.length > timestampIndex) {
      final timestamp = _parseTimestamp(values[timestampIndex]);
      if (timestamp != null) return timestamp;
    }
    if (dateIndex != null && values.length > dateIndex) {
      final date = values[dateIndex].trim();
      final time = timeIndex != null && values.length > timeIndex
          ? values[timeIndex].trim()
          : '';
      return _parseTimestamp(time.isEmpty ? date : '$date $time');
    }
    return null;
  }

  static DateTime? _parseTimestamp(String value) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) return null;
    final direct = DateTime.tryParse(trimmed);
    if (direct != null) return direct.toUtc();

    final normalized = trimmed.replaceFirst(' ', 'T');
    return DateTime.tryParse(normalized)?.toUtc();
  }

  static String _normalizeColumn(String value) {
    return value.trim().toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '_');
  }

  static String _outputPath(String sourcePath) {
    final file = File(sourcePath);
    final directory = file.parent.path;
    final name = file.uri.pathSegments.isEmpty
        ? 'merged_data'
        : file.uri.pathSegments.last.replaceFirst(RegExp(r'\.[^.]+$'), '');
    final timestamp = DateTime.now()
        .toIso8601String()
        .replaceAll(RegExp(r'[:.]'), '')
        .replaceFirst('T', '_')
        .replaceFirst(RegExp(r'Z$'), '');
    return '$directory/${name}_merged_$timestamp.csv';
  }

  static String _toCsvLine(List<String> values) {
    return values.map(_escapeCsv).join(',');
  }

  static String _escapeCsv(String value) {
    if (!value.contains(RegExp('[",\\n\\r]'))) return value;
    return '"${value.replaceAll('"', '""')}"';
  }

  static String _detectSeparator(String line) {
    final commaCount = ','.allMatches(line).length;
    final semicolonCount = ';'.allMatches(line).length;
    return semicolonCount > commaCount ? ';' : ',';
  }

  static List<String> _splitDelimited(String line, String separator) {
    final values = <String>[];
    final buffer = StringBuffer();
    var inQuotes = false;
    for (var index = 0; index < line.length; index++) {
      final character = line[index];
      if (character == '"') {
        if (inQuotes && index + 1 < line.length && line[index + 1] == '"') {
          buffer.write('"');
          index++;
        } else {
          inQuotes = !inQuotes;
        }
      } else if (character == separator && !inQuotes) {
        values.add(buffer.toString());
        buffer.clear();
      } else {
        buffer.write(character);
      }
    }
    values.add(buffer.toString());
    return values;
  }
}

class _TimedRecord {
  final DateTime timestamp;
  final Map<String, String> values;

  const _TimedRecord({required this.timestamp, required this.values});
}
