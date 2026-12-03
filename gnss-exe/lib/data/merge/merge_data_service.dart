import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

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

enum MergeMatchMode { nearest, mean }

class FrogFileInfo {
  final int records;
  final DateTime firstTimestamp;
  final DateTime lastTimestamp;
  final double intervalSeconds;
  final int suggestedToleranceSeconds;

  const FrogFileInfo({
    required this.records,
    required this.firstTimestamp,
    required this.lastTimestamp,
    required this.intervalSeconds,
    required this.suggestedToleranceSeconds,
  });
}

class MergeResult {
  final String outputPath;
  final String? rawCsvPath;
  final String? dataCsvPath;
  final int sourceRows;
  final int matchedRows;
  final int unmatchedRows;

  const MergeResult({
    required this.outputPath,
    required this.sourceRows,
    required this.matchedRows,
    required this.unmatchedRows,
    this.rawCsvPath,
    this.dataCsvPath,
  });
}

class MergeDataService {
  static const _frogFields = ['latitude', 'longitude', 'altitude'];
  static const _labViewEpochSecondsFromUnix = -2082844800;
  static const _uint64Scale = 18446744073709551616.0;
  static const _istOffset = Duration(hours: 5, minutes: 30);
  static const _measCount = 28;
  static const _distCount = 240;
  static const _distOffset = 394;

  static const _dataParameters = <int, String>{
    17: 'dCn_[1/cm3]',
    18: 'PM2.5_classic_[ug/m3]',
    19: 'PM4_classic_[ug/m3]',
    20: 'PM10_classic_[ug/m3]',
    21: 'PM1_classic_[ug/m3]',
    22: 'PM_thoracic_[ug/m3]',
    23: 'PM_alveolic_[ug/m3]',
    24: 'PM_respirable_[ug/m3]',
    25: 'PM_tot_classic_[ug/m3]',
    26: 'PM2.5_ambient_[ug/m3]',
    27: 'PM4_ambient_[ug/m3]',
    28: 'PM10_ambient_[ug/m3]',
    29: 'PM1_ambient_[ug/m3]',
    30: 'PM_tot_ambient_[ug/m3]',
  };

  static Future<MergeResult> mergeFiles({
    required String gpsPath,
    required String sourcePath,
    required Duration tolerance,
    required Set<MergeParameter> parameters,
    MergeMatchMode matchMode = MergeMatchMode.nearest,
    String? outputDirectory,
  }) async {
    final cleanGpsPath = _cleanPath(gpsPath);
    final cleanSourcePath = _cleanPath(sourcePath);
    if (cleanSourcePath.toLowerCase().endsWith('.frog')) {
      return _mergeFrogFile(
        gpsPath: cleanGpsPath,
        frogPath: cleanSourcePath,
        tolerance: tolerance,
        parameters: parameters,
        matchMode: matchMode,
        outputDirectory: outputDirectory,
      );
    }
    return _mergeDelimitedFiles(
      gpsPath: cleanGpsPath,
      sourcePath: cleanSourcePath,
      tolerance: tolerance,
      parameters: parameters,
      matchMode: matchMode,
      outputDirectory: outputDirectory,
    );
  }

  static Future<FrogFileInfo> inspectFrogFile(String frogPath) async {
    final frogFile = File(_cleanPath(frogPath));
    if (!await frogFile.exists()) {
      throw FileSystemException('File not found', frogPath);
    }

    final bytes = await frogFile.readAsBytes();
    final data = ByteData.sublistView(bytes);
    final timestamps = _parseFrogChunks(bytes, data)
        .where((chunk) => chunk.name == 'geolocation')
        .map((chunk) => _readLabViewTimestamp(data, chunk.payloadOffset))
        .toList(growable: false);
    if (timestamps.isEmpty) {
      throw const FormatException('FROG file has no geolocation chunks.');
    }

    final intervals = <double>[
      for (var index = 1; index < timestamps.length; index++)
        timestamps[index]
                .difference(timestamps[index - 1])
                .inMilliseconds
                .abs() /
            1000,
    ]..sort();
    final medianInterval =
        intervals.isEmpty ? 0.0 : intervals[intervals.length ~/ 2];
    return FrogFileInfo(
      records: timestamps.length,
      firstTimestamp: timestamps.first,
      lastTimestamp: timestamps.last,
      intervalSeconds: double.parse(medianInterval.toStringAsFixed(2)),
      suggestedToleranceSeconds: _suggestedToleranceSeconds(medianInterval),
    );
  }

  static Future<MergeResult> _mergeDelimitedFiles({
    required String gpsPath,
    required String sourcePath,
    required Duration tolerance,
    required Set<MergeParameter> parameters,
    required MergeMatchMode matchMode,
    String? outputDirectory,
  }) async {
    final gpsRecords = await _readGpsRecords(gpsPath);
    final sourceRecords = await _readRecords(sourcePath);
    if (gpsRecords.isEmpty) {
      throw const FormatException('GPS file has no readable timestamp rows.');
    }
    if (sourceRecords.isEmpty) {
      throw const FormatException(
        'Source file has no readable timestamp rows.',
      );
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
      final gps = _gpsMatch(source.timestamp, gpsRecords, tolerance, matchMode);
      if (gps != null) matched++;
      outputRows.add([
        for (final column in sourceHeader) source.values[column] ?? '',
        for (final parameter in parameters) _gpsValue(gps, parameter),
        gps == null
            ? ''
            : source.timestamp
                .difference(gps.record.timestamp)
                .inMilliseconds
                .abs()
                .toString(),
      ]);
    }

    final outputPath = _timestampedOutputPath(
      sourcePath,
      'csv',
      outputDirectory: outputDirectory,
    );
    await File(outputPath).parent.create(recursive: true);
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

  static Future<MergeResult> _mergeFrogFile({
    required String gpsPath,
    required String frogPath,
    required Duration tolerance,
    required Set<MergeParameter> parameters,
    required MergeMatchMode matchMode,
    String? outputDirectory,
  }) async {
    final gpsRecords = await _readGpsRecords(gpsPath);
    if (gpsRecords.isEmpty) {
      throw const FormatException('GPS file has no readable timestamp rows.');
    }
    gpsRecords.sort((a, b) => a.timestamp.compareTo(b.timestamp));

    final frogFile = File(_cleanPath(frogPath));
    if (!await frogFile.exists()) {
      throw FileSystemException('File not found', frogPath);
    }

    final bytes = await frogFile.readAsBytes();
    final data = ByteData.sublistView(bytes);
    final chunks = _parseFrogChunks(bytes, data);
    final geoChunks = chunks
        .where((chunk) => chunk.name == 'geolocation')
        .toList(growable: false);
    final measChunks = chunks
        .where((chunk) => chunk.name == 'meas_data')
        .toList(growable: false);
    if (geoChunks.isEmpty) {
      throw const FormatException('FROG file has no geolocation chunks.');
    }
    if (geoChunks.length != measChunks.length) {
      throw const FormatException(
        'FROG geolocation and measurement counts do not match.',
      );
    }

    final outputPath = _frogOutputPath(
      frogPath,
      outputDirectory: outputDirectory,
    );
    final rawCsvPath = _replaceExtension(outputPath, '_raw.csv');
    final dataCsvPath = _replaceExtension(outputPath, '_data.csv');
    final meta = _frogMetadata(bytes, chunks);
    final frogRecords = _frogRecords(bytes, data, chunks);
    final rawRows = <Map<String, Object?>>[];
    final selected = parameters.map((parameter) => parameter.name).toSet();

    var matched = 0;
    for (var index = 0; index < geoChunks.length; index++) {
      final geo = geoChunks[index];
      if (geo.payloadSize < 41) {
        throw const FormatException('Unexpected FROG geolocation chunk size.');
      }

      final frogTime = _readLabViewTimestamp(data, geo.payloadOffset);
      final gps = _gpsMatch(frogTime, gpsRecords, tolerance, matchMode);
      final deltaMs = gps == null
          ? null
          : frogTime.difference(gps.record.timestamp).inMilliseconds.abs();

      final latOffset = geo.payloadOffset + 16;
      var latitude = data.getFloat64(latOffset);
      var longitude = data.getFloat64(latOffset + 8);
      var altitude = data.getFloat64(latOffset + 16);

      if (gps != null) {
        matched++;
        if (selected.contains('latitude')) {
          latitude = _gpsDouble(gps, const ['latitude', 'lat']) ?? latitude;
        }
        if (selected.contains('longitude')) {
          longitude =
              _gpsDouble(gps, const ['longitude', 'lon', 'lng']) ?? longitude;
        }
        if (selected.contains('altitude')) {
          altitude = _gpsDouble(gps, const ['altitude_m', 'altitude', 'alt']) ??
              altitude;
        }
        data.setFloat64(latOffset, latitude);
        data.setFloat64(latOffset + 8, longitude);
        data.setFloat64(latOffset + 16, altitude);
      }

      final rawRow = <String, Object?>{
        'index': index,
        'frog_time_ist': _formatIst(frogTime),
        'matched': gps != null,
        'gps_time': gps == null
            ? ''
            : gps.record.values['raw_timestamp'] ??
                gps.record.timestamp.toIso8601String(),
        'delta_s': deltaMs == null ? '' : (deltaMs / 1000).toStringAsFixed(3),
        'n_fixes': gps?.sampleCount ?? 0,
        'time_reconstructed':
            gps == null ? '' : gps.record.values['time_reconstructed'] ?? false,
        'latitude': latitude,
        'longitude': longitude,
        'altitude': altitude,
      };
      if (gps != null) {
        for (final parameter in parameters) {
          if (!_frogFields.contains(parameter.name)) {
            rawRow[parameter.name] = _gpsValue(gps, parameter);
          }
        }
      }
      rawRow.addAll(meta);
      if (index < frogRecords.length) rawRow.addAll(frogRecords[index]);
      rawRows.add(rawRow);
    }

    await File(outputPath).parent.create(recursive: true);
    await File(outputPath).writeAsBytes(bytes, flush: true);
    await _writeRawFrogCsv(rawCsvPath, rawRows, meta, parameters);
    await _writeFrogDataCsv(dataCsvPath, data, measChunks, rawRows);

    return MergeResult(
      outputPath: outputPath,
      rawCsvPath: rawCsvPath,
      dataCsvPath: dataCsvPath,
      sourceRows: geoChunks.length,
      matchedRows: matched,
      unmatchedRows: geoChunks.length - matched,
    );
  }

  static Future<List<_TimedRecord>> _readRecords(String path) {
    return _readDelimitedRecords(path, isGps: false);
  }

  static Future<List<_TimedRecord>> _readGpsRecords(String path) {
    return _readDelimitedRecords(path, isGps: true);
  }

  static Future<List<_TimedRecord>> _readDelimitedRecords(
    String path, {
    required bool isGps,
  }) async {
    final file = File(_cleanPath(path));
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
    final normalizedHeader = header.map(_normalizeColumn).toList();
    final timestampIndex = _timestampIndex(header);
    final dateIndex = _dateIndex(header);
    final timeIndex = _timeIndex(header);
    final utcTimeIndex = normalizedHeader.indexOf('utc_time');
    final localTimeIndex = normalizedHeader.indexOf('local_time');
    if (timestampIndex == null &&
        dateIndex == null &&
        (!isGps || (utcTimeIndex < 0 && localTimeIndex < 0))) {
      throw FormatException('No timestamp column found in $path.');
    }

    final rawRecords = <_RawDelimitedRecord>[];
    for (final line in nonEmpty.skip(1)) {
      final values = _splitDelimited(line, separator);
      final row = {
        for (var index = 0; index < header.length; index++)
          header[index]: index < values.length ? values[index].trim() : '',
      };
      final normalizedRow = {
        for (final entry in row.entries)
          _normalizeColumn(entry.key): entry.value.trim(),
      };
      var timestamp = _recordTimestamp(
        values,
        timestampIndex: timestampIndex,
        dateIndex: dateIndex,
        timeIndex: timeIndex,
      );
      var hasSeconds = true;
      var rawTimestamp =
          timestampIndex != null && values.length > timestampIndex
              ? values[timestampIndex].trim()
              : '';
      if (timestamp == null && isGps) {
        final phoneIndex = utcTimeIndex >= 0 ? utcTimeIndex : localTimeIndex;
        final phoneValue = phoneIndex >= 0 && values.length > phoneIndex
            ? values[phoneIndex]
            : '';
        final parsed = _parsePhoneTimestamp(
          phoneValue,
          utc: utcTimeIndex >= 0,
        );
        timestamp = parsed?.timestamp;
        hasSeconds = parsed?.hasSeconds ?? true;
        rawTimestamp = phoneValue.trim();
      }
      if (timestamp == null) continue;
      if (isGps &&
          (_parseDouble(normalizedRow['latitude']) == null ||
              _parseDouble(normalizedRow['longitude']) == null)) {
        continue;
      }
      row['raw_timestamp'] = rawTimestamp;
      rawRecords.add(_RawDelimitedRecord(
        timestamp: timestamp,
        hasSeconds: hasSeconds,
        values: row,
      ));
    }

    if (!isGps || rawRecords.every((record) => record.hasSeconds)) {
      return [
        for (final record in rawRecords)
          _TimedRecord(timestamp: record.timestamp, values: record.values),
      ];
    }

    return _reconstructMinuteResolutionGps(rawRecords);
  }

  static List<_TimedRecord> _reconstructMinuteResolutionGps(
    List<_RawDelimitedRecord> records,
  ) {
    final runs = <List<_RawDelimitedRecord>>[];
    for (final record in records) {
      if (runs.isNotEmpty &&
          runs.last.first.timestamp.isAtSameMomentAs(record.timestamp)) {
        runs.last.add(record);
      } else {
        runs.add([record]);
      }
    }

    final reconstructed = <_TimedRecord>[];
    for (var runIndex = 0; runIndex < runs.length; runIndex++) {
      final run = runs[runIndex];
      final count = run.length;
      for (var index = 0; index < count; index++) {
        final record = run[index];
        final offsetSeconds = runIndex == 0 && runs.length > 1
            ? 60 - count + index
            : runIndex == runs.length - 1
                ? index
                : index * 60.0 / count;
        final timestamp = record.timestamp.add(Duration(
          milliseconds: (offsetSeconds.clamp(0, 59.999) * 1000).round(),
        ));
        reconstructed.add(_TimedRecord(
          timestamp: timestamp,
          values: {
            ...record.values,
            'raw_timestamp': _formatIst(timestamp, milliseconds: false),
            'time_reconstructed': 'true',
          },
        ));
      }
    }
    return reconstructed;
  }

  static String _gpsValue(_GpsMatch? match, MergeParameter parameter) {
    final record = match?.record;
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

  static double? _gpsDouble(_GpsMatch match, List<String> candidates) {
    final averagedValues = match.averagedValues;
    if (averagedValues != null) {
      for (final candidate in candidates) {
        final value = averagedValues[_normalizeColumn(candidate)];
        if (value != null) return value;
      }
    }
    return _parseDouble(_first(match.record, candidates));
  }

  static _GpsMatch? _gpsMatch(
    DateTime timestamp,
    List<_TimedRecord> records,
    Duration tolerance,
    MergeMatchMode mode,
  ) {
    final nearest = _nearestGps(timestamp, records, tolerance);
    if (nearest == null) return null;
    if (mode == MergeMatchMode.nearest) {
      return _GpsMatch(record: nearest, sampleCount: 1);
    }

    final halfWindowMs = tolerance.inMilliseconds / 2;
    final windowRecords = [
      for (final record in records)
        if (record.timestamp.difference(timestamp).inMilliseconds.abs() <=
            halfWindowMs)
          record,
    ];
    if (windowRecords.isEmpty) {
      return _GpsMatch(record: nearest, sampleCount: 1);
    }

    return _GpsMatch(
      record: nearest,
      sampleCount: windowRecords.length,
      averagedValues: {
        for (final entry in const <String, List<String>>{
          'latitude': ['latitude', 'lat'],
          'longitude': ['longitude', 'lon', 'lng'],
          'altitude': ['altitude_m', 'altitude', 'alt'],
        }.entries)
          if (_averageValue(windowRecords, entry.value) != null)
            entry.key: _averageValue(windowRecords, entry.value)!,
      },
    );
  }

  static double? _averageValue(
    List<_TimedRecord> records,
    List<String> candidates,
  ) {
    final values = [
      for (final record in records)
        if (_parseDouble(_first(record, candidates)) != null)
          _parseDouble(_first(record, candidates))!,
    ];
    if (values.isEmpty) return null;
    return values.reduce((a, b) => a + b) / values.length;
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
    final normalizedDirect = DateTime.tryParse(normalized);
    if (normalizedDirect != null) return normalizedDirect.toUtc();

    final phone = _parsePhoneTimestamp(trimmed, utc: false);
    return phone?.timestamp;
  }

  static _ParsedTimestamp? _parsePhoneTimestamp(
    String value, {
    required bool utc,
  }) {
    final trimmed = value.trim();
    final match = RegExp(
      r'^(\d{1,2})-(\d{1,2})-(\d{4})[ T](\d{1,2}):(\d{2})(?::(\d{2}))?$',
    ).firstMatch(trimmed);
    if (match == null) return null;
    final day = int.parse(match.group(1)!);
    final month = int.parse(match.group(2)!);
    final year = int.parse(match.group(3)!);
    final hour = int.parse(match.group(4)!);
    final minute = int.parse(match.group(5)!);
    final second = int.tryParse(match.group(6) ?? '') ?? 0;
    final timestamp = utc
        ? DateTime.utc(year, month, day, hour, minute, second)
        : DateTime.utc(year, month, day, hour, minute, second)
            .subtract(_istOffset);
    return _ParsedTimestamp(
      timestamp: timestamp,
      hasSeconds: match.group(6) != null,
    );
  }

  static List<_FrogChunk> _parseFrogChunks(Uint8List bytes, ByteData data) {
    var offset = 0;
    final chunks = <_FrogChunk>[];
    while (offset < bytes.length) {
      if (offset + 4 > bytes.length) {
        throw const FormatException('Invalid FROG chunk header.');
      }
      final nameLength = data.getUint32(offset);
      offset += 4;
      if (offset + nameLength + 4 > bytes.length) {
        throw const FormatException('Invalid FROG chunk name.');
      }
      final name = ascii.decode(bytes.sublist(offset, offset + nameLength));
      offset += nameLength;
      final payloadSize = data.getUint32(offset);
      offset += 4;
      if (offset + payloadSize > bytes.length) {
        throw const FormatException('Invalid FROG chunk payload.');
      }
      chunks.add(_FrogChunk(
        name: name,
        payloadOffset: offset,
        payloadSize: payloadSize,
      ));
      offset += payloadSize;
    }
    if (offset != bytes.length) {
      throw const FormatException('FROG chunk walk did not end at EOF.');
    }
    return chunks;
  }

  static DateTime _readLabViewTimestamp(ByteData data, int offset) {
    final secondsSince1904 = data.getInt64(offset);
    final fraction = data.getUint64(offset + 8);
    final secondsSinceUnix = secondsSince1904 + _labViewEpochSecondsFromUnix;
    final microseconds = (fraction.toDouble() / _uint64Scale * 1000000).round();
    return DateTime.fromMillisecondsSinceEpoch(
      secondsSinceUnix * 1000,
      isUtc: true,
    ).add(Duration(microseconds: microseconds));
  }

  static Map<String, Object?> _frogMetadata(
    Uint8List bytes,
    List<_FrogChunk> chunks,
  ) {
    final meta = <String, Object?>{};
    final byName = {for (final chunk in chunks) chunk.name: chunk};
    final measInfo = byName['meas_info'];
    if (measInfo != null) {
      final block = bytes.sublist(measInfo.payloadOffset, measInfo.endOffset);
      final newline = block.indexOf(10);
      if (newline >= 0 && newline + 11 <= block.length) {
        meta['frog_date'] = latin1.decode(
          block.sublist(newline + 1, newline + 11),
        );
      }
    }
    final settings = byName['record_settings'];
    if (settings != null) {
      final strings = _lengthPrefixedStrings(
        bytes.sublist(settings.payloadOffset, settings.endOffset),
      );
      const names = [
        'frog_record_name',
        'frog_operator',
        'frog_interval_s',
        'frog_start_time',
      ];
      for (var index = 0;
          index < strings.length && index < names.length;
          index++) {
        meta[names[index]] = strings[index];
      }
    }
    final calibration = byName['calibrationfunctions'];
    if (calibration != null) {
      final end =
          calibration.payloadOffset + calibration.payloadSize.clamp(0, 400);
      final strings = _lengthPrefixedStrings(
        bytes.sublist(calibration.payloadOffset, end),
        minLength: 6,
      );
      if (strings.isNotEmpty) meta['frog_calibration_file'] = strings.first;
    }
    return meta;
  }

  static List<Map<String, Object?>> _frogRecords(
    Uint8List bytes,
    ByteData data,
    List<_FrogChunk> chunks,
  ) {
    final geos = chunks.where((chunk) => chunk.name == 'geolocation').toList();
    final meas = chunks.where((chunk) => chunk.name == 'meas_data').toList();
    final distributions = chunks
        .where((chunk) => chunk.name == 'distributions_sensorsignals')
        .toList();
    final rows = <Map<String, Object?>>[];
    for (var index = 0; index < geos.length; index++) {
      final row = <String, Object?>{
        'geo_flag': bytes[geos[index].payloadOffset + 40],
      };
      if (index < meas.length) {
        final chunk = meas[index];
        row['meas_time_ist'] =
            _formatIst(_readLabViewTimestamp(data, chunk.payloadOffset));
        final count = ((chunk.payloadSize - 16) ~/ 4).clamp(0, _measCount);
        for (var measIndex = 0; measIndex < count; measIndex++) {
          final valueOffset = chunk.payloadOffset + 16 + 4 * measIndex;
          final unsigned = data.getUint32(valueOffset);
          final float = data.getFloat32(valueOffset);
          row['meas_${measIndex.toString().padLeft(2, '0')}'] =
              unsigned > 0 && unsigned < 0x00800000
                  ? unsigned
                  : double.parse(float.toStringAsPrecision(7));
        }
      }
      if (index < distributions.length) {
        final chunk = distributions[index];
        row['dist_time_ist'] =
            _formatIst(_readLabViewTimestamp(data, chunk.payloadOffset));
        final count =
            ((chunk.payloadSize - _distOffset) ~/ 8).clamp(0, _distCount);
        for (var distIndex = 0; distIndex < count; distIndex++) {
          final valueOffset = chunk.payloadOffset + _distOffset + 8 * distIndex;
          row['dist_ch${distIndex.toString().padLeft(3, '0')}'] = double.parse(
              data.getFloat64(valueOffset).toStringAsPrecision(10));
        }
        final tailStart = chunk.payloadOffset + _distOffset + 8 * _distCount;
        if (tailStart < chunk.endOffset) {
          row['dist_tail_hex'] =
              _hex(bytes.sublist(tailStart, chunk.endOffset));
        }
      }
      rows.add(row);
    }
    return rows;
  }

  static Future<void> _writeRawFrogCsv(
    String path,
    List<Map<String, Object?>> rows,
    Map<String, Object?> meta,
    Set<MergeParameter> parameters,
  ) async {
    final extra = [
      for (final parameter in const [
        MergeParameter.timestamp,
        MergeParameter.speed,
        MergeParameter.bearing,
        MergeParameter.sourceMode,
      ])
        if (parameters.contains(parameter)) parameter.name,
    ];
    final header = [
      'index',
      'frog_time_ist',
      'meas_time_ist',
      'dist_time_ist',
      'matched',
      'gps_time',
      'delta_s',
      'n_fixes',
      'time_reconstructed',
      'latitude',
      'longitude',
      'altitude',
      ...extra,
      for (final column in const [
        'frog_date',
        'frog_record_name',
        'frog_operator',
        'frog_interval_s',
        'frog_start_time',
        'frog_instrument',
        'frog_calibration_file',
        'frog_dist_cal_file',
      ])
        if (meta.containsKey(column)) column,
      'geo_flag',
      for (var index = 0; index < _measCount; index++)
        if (rows.any(
          (row) => row.containsKey('meas_${index.toString().padLeft(2, '0')}'),
        ))
          'meas_${index.toString().padLeft(2, '0')}',
      for (var index = 0; index < _distCount; index++)
        if (rows.any(
          (row) =>
              row.containsKey('dist_ch${index.toString().padLeft(3, '0')}'),
        ))
          'dist_ch${index.toString().padLeft(3, '0')}',
      'dist_tail_hex',
    ];
    final csvRows = [
      header,
      for (final row in rows)
        [for (final column in header) '${row[column] ?? ''}'],
    ];
    await File(path).writeAsString(
      csvRows.map(_toCsvLine).join('\n'),
      flush: true,
    );
  }

  static Future<void> _writeFrogDataCsv(
    String path,
    ByteData data,
    List<_FrogChunk> measChunks,
    List<Map<String, Object?>> rows,
  ) async {
    final output = <List<String>>[
      [
        'timestamp_IST',
        'Latitude',
        'Longitude',
        'Altitude_[m]',
        ..._dataParameters.values,
      ],
    ];
    for (var index = 0;
        index < rows.length && index < measChunks.length;
        index++) {
      final chunk = measChunks[index];
      if (chunk.payloadSize < 128) continue;
      final secondsSince1904 = data.getUint64(chunk.payloadOffset);
      final timestamp = DateTime.fromMillisecondsSinceEpoch(
        (secondsSince1904 + _labViewEpochSecondsFromUnix) * 1000,
        isUtc: true,
      );
      output.add([
        _formatFrogDataTimestamp(timestamp),
        '${rows[index]['latitude'] ?? ''}',
        '${rows[index]['longitude'] ?? ''}',
        '${rows[index]['altitude'] ?? ''}',
        for (final parameterIndex in _dataParameters.keys)
          data
              .getFloat32(chunk.payloadOffset + 8 + 4 * (parameterIndex - 1))
              .toStringAsFixed(2),
      ]);
    }
    await File(path).writeAsString(
      output.map(_toCsvLine).join('\n'),
      flush: true,
    );
  }

  static List<String> _lengthPrefixedStrings(
    Uint8List bytes, {
    int minLength = 2,
    int maxLength = 120,
  }) {
    final strings = <String>[];
    var offset = 0;
    final data = ByteData.sublistView(bytes);
    while (offset + 4 < bytes.length) {
      final length = data.getUint32(offset);
      final end = offset + 4 + length;
      if (length >= minLength &&
          length <= maxLength &&
          end <= bytes.length &&
          bytes.sublist(offset + 4, end).every(
              (byte) => (byte >= 0x20 && byte <= 0x7e) || byte == 0xb5)) {
        strings.add(latin1.decode(bytes.sublist(offset + 4, end)));
        offset = end;
      } else {
        offset++;
      }
    }
    return strings;
  }

  static String _normalizeColumn(String value) {
    return value.trim().toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '_');
  }

  static String _cleanPath(String value) {
    return value.trim().replaceAll(RegExp(r'''^['"]|['"]$'''), '');
  }

  static int _suggestedToleranceSeconds(double intervalSeconds) {
    const chips = [1, 10, 30, 60, 300, 600, 1800, 3600];
    return chips.firstWhere(
      (seconds) => seconds >= intervalSeconds,
      orElse: () => chips.last,
    );
  }

  static String _timestampedOutputPath(
    String sourcePath,
    String extension, {
    String? outputDirectory,
  }) {
    final file = File(_cleanPath(sourcePath));
    final requestedDirectory = outputDirectory?.trim();
    final directory = requestedDirectory == null || requestedDirectory.isEmpty
        ? file.parent.path
        : requestedDirectory;
    final name = file.uri.pathSegments.isEmpty
        ? 'merged_data'
        : file.uri.pathSegments.last.replaceFirst(RegExp(r'\.[^.]+$'), '');
    final timestamp = DateTime.now()
        .toIso8601String()
        .replaceAll(RegExp(r'[:.]'), '')
        .replaceFirst('T', '_')
        .replaceFirst(RegExp(r'Z$'), '');
    return '$directory/${name}_merged_$timestamp.$extension';
  }

  static String _frogOutputPath(
    String frogPath, {
    String? outputDirectory,
  }) {
    final file = File(_cleanPath(frogPath));
    final requestedDirectory = outputDirectory?.trim();
    final directory = requestedDirectory == null || requestedDirectory.isEmpty
        ? '${file.parent.path}/merged'
        : requestedDirectory;
    final name = file.uri.pathSegments.isEmpty
        ? 'merged.frog'
        : file.uri.pathSegments.last;
    return '$directory/$name';
  }

  static String _replaceExtension(String path, String suffix) {
    return path.replaceFirst(RegExp(r'\.[^.]+$'), suffix);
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
    final tabCount = '\t'.allMatches(line).length;
    if (tabCount > commaCount && tabCount > semicolonCount) return '\t';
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

  static double? _parseDouble(String? value) {
    if (value == null) return null;
    final trimmed = value.trim();
    if (trimmed.isEmpty ||
        trimmed == 'nan' ||
        trimmed == 'NaN' ||
        trimmed == 'None') {
      return null;
    }
    return double.tryParse(trimmed);
  }

  static String _formatIst(
    DateTime timestamp, {
    bool milliseconds = true,
  }) {
    final ist = timestamp.toUtc().add(_istOffset);
    final date =
        '${ist.year.toString().padLeft(4, '0')}-${ist.month.toString().padLeft(2, '0')}-${ist.day.toString().padLeft(2, '0')}';
    final time =
        '${ist.hour.toString().padLeft(2, '0')}:${ist.minute.toString().padLeft(2, '0')}:${ist.second.toString().padLeft(2, '0')}';
    final millis =
        milliseconds ? '.${ist.millisecond.toString().padLeft(3, '0')}' : '';
    return '${date}T$time$millis+05:30';
  }

  static String _formatFrogDataTimestamp(DateTime timestamp) {
    final ist = timestamp.toUtc().add(_istOffset);
    return '${ist.day.toString().padLeft(2, '0')}/'
        '${ist.month.toString().padLeft(2, '0')}/'
        '${ist.year.toString().padLeft(4, '0')} - '
        '${ist.hour.toString().padLeft(2, '0')}:'
        '${ist.minute.toString().padLeft(2, '0')}:'
        '${ist.second.toString().padLeft(2, '0')}';
  }

  static String _hex(List<int> bytes) {
    const digits = '0123456789abcdef';
    final buffer = StringBuffer();
    for (final byte in bytes) {
      buffer
        ..write(digits[(byte >> 4) & 0x0f])
        ..write(digits[byte & 0x0f]);
    }
    return buffer.toString();
  }
}

class _TimedRecord {
  final DateTime timestamp;
  final Map<String, String> values;

  const _TimedRecord({required this.timestamp, required this.values});
}

class _GpsMatch {
  final _TimedRecord record;
  final int sampleCount;
  final Map<String, double>? averagedValues;

  const _GpsMatch({
    required this.record,
    required this.sampleCount,
    this.averagedValues,
  });
}

class _RawDelimitedRecord {
  final DateTime timestamp;
  final bool hasSeconds;
  final Map<String, String> values;

  const _RawDelimitedRecord({
    required this.timestamp,
    required this.hasSeconds,
    required this.values,
  });
}

class _ParsedTimestamp {
  final DateTime timestamp;
  final bool hasSeconds;

  const _ParsedTimestamp({
    required this.timestamp,
    required this.hasSeconds,
  });
}

class _FrogChunk {
  final String name;
  final int payloadOffset;
  final int payloadSize;

  const _FrogChunk({
    required this.name,
    required this.payloadOffset,
    required this.payloadSize,
  });

  int get endOffset => payloadOffset + payloadSize;
}
