import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:skytrack_gps_explorer/data/merge/merge_data_service.dart';

void main() {
  test('merges source rows with nearest GPS timestamp inside tolerance',
      () async {
    final directory = await Directory.systemTemp.createTemp('merge_test_');
    addTearDown(() => directory.delete(recursive: true));

    final gps = File('${directory.path}/gps.txt');
    await gps.writeAsString(
      'timestamp;latitude;longitude;altitude_m;speed_kmh;bearing_deg;source_mode\n'
      '2026-10-01T10:00:00Z;19.000001;72.000001;10.5;1.2;45.0;external\n'
      '2026-10-01T10:02:00Z;19.000002;72.000002;11.5;1.3;46.0;device\n',
    );

    final source = File('${directory.path}/frog.csv');
    await source.writeAsString(
      'date,time,reading\n'
      '2026-10-01,10:00:20Z,A\n'
      '2026-10-01,10:10:00Z,B\n',
    );

    final result = await MergeDataService.mergeFiles(
      gpsPath: gps.path,
      sourcePath: source.path,
      tolerance: const Duration(minutes: 1),
      parameters: const {
        MergeParameter.latitude,
        MergeParameter.longitude,
        MergeParameter.altitude,
        MergeParameter.sourceMode,
      },
    );

    expect(result.sourceRows, 2);
    expect(result.matchedRows, 1);
    expect(result.unmatchedRows, 1);

    final output = await File(result.outputPath).readAsString();
    expect(
      output,
      contains(
        'gps_latitude,gps_longitude,gps_altitude_m,gps_source_mode,merge_time_delta_ms',
      ),
    );
    expect(output, contains('19.000001,72.000001,10.5,external,20000'));
  });

  test('writes merged delimited output to requested output folder', () async {
    final directory = await Directory.systemTemp.createTemp('merge_test_');
    addTearDown(() => directory.delete(recursive: true));

    final gps = File('${directory.path}/gps.txt');
    await gps.writeAsString(
      'timestamp;latitude;longitude;altitude_m\n'
      '2026-10-01T10:00:00Z;19.000001;72.000001;10.5\n',
    );
    final source = File('${directory.path}/source.csv');
    await source.writeAsString(
      'timestamp,reading\n'
      '2026-10-01T10:00:01Z,A\n',
    );
    final outputDirectory = Directory('${directory.path}/client_output');

    final result = await MergeDataService.mergeFiles(
      gpsPath: gps.path,
      sourcePath: source.path,
      tolerance: const Duration(seconds: 1),
      parameters: const {MergeParameter.latitude},
      outputDirectory: outputDirectory.path,
    );

    expect(result.outputPath, startsWith(outputDirectory.path));
    expect(await File(result.outputPath).exists(), isTrue);
    expect(result.matchedRows, 1);
  });

  test('patches client FROG geolocation chunks and writes sidecar CSVs',
      () async {
    final directory = await Directory.systemTemp.createTemp('frog_merge_test_');
    addTearDown(() => directory.delete(recursive: true));

    final sourceFrog = File('${directory.path}/TEST 01 2026-04-01.data.frog');
    await sourceFrog.writeAsBytes(
      _frogBytes([
        DateTime.utc(2026, 4, 1, 5, 32, 48),
        DateTime.utc(2026, 4, 1, 5, 33, 48),
      ]),
    );
    final gps = File('${directory.path}/20260401_110238841.txt');
    await gps.writeAsString(
      'timestamp;latitude;longitude;altitude_m;speed_kmh;bearing_deg\n'
      '2026-04-01T11:02:48+05:30;28.340971;79.403003;167.83;0.00;\n'
      '2026-04-01T11:03:48+05:30;28.340972;79.403004;168.83;0.00;\n',
    );
    final originalBytes = await sourceFrog.readAsBytes();

    final result = await MergeDataService.mergeFiles(
      gpsPath: gps.path,
      sourcePath: sourceFrog.path,
      tolerance: const Duration(seconds: 60),
      parameters: const {
        MergeParameter.timestamp,
        MergeParameter.latitude,
        MergeParameter.longitude,
        MergeParameter.altitude,
        MergeParameter.sourceMode,
      },
    );

    expect(result.sourceRows, 2);
    expect(result.matchedRows, 2);
    expect(result.unmatchedRows, 0);
    expect(result.outputPath, endsWith('/merged/TEST 01 2026-04-01.data.frog'));
    expect(result.rawCsvPath, isNotNull);
    expect(result.dataCsvPath, isNotNull);

    final outputFile = File(result.outputPath);
    final rawCsv = File(result.rawCsvPath!);
    final dataCsv = File(result.dataCsvPath!);
    expect(await outputFile.exists(), isTrue);
    expect(await rawCsv.exists(), isTrue);
    expect(await dataCsv.exists(), isTrue);

    final outputBytes = await outputFile.readAsBytes();
    expect(outputBytes.length, originalBytes.length);

    final originalGeo = _firstGeolocation(originalBytes);
    final mergedGeo = _firstGeolocation(outputBytes);
    expect(originalGeo.latitude, -1.0);
    expect(originalGeo.longitude, -1.0);
    expect(originalGeo.altitude, -1.0);
    expect(mergedGeo.latitude, closeTo(28.340971, 0.0000001));
    expect(mergedGeo.longitude, closeTo(79.403003, 0.0000001));
    expect(mergedGeo.altitude, closeTo(167.83, 0.0000001));

    final rawOutput = await rawCsv.readAsString();
    expect(rawOutput, contains('frog_time_ist'));
    expect(rawOutput, contains('28.340971'));
    expect(rawOutput, contains('frog_record_name'));

    final dataOutput = await dataCsv.readAsString();
    expect(dataOutput, contains('timestamp_IST,Latitude,Longitude'));
    expect(dataOutput, contains('01/04/2026 - 11:02:48'));
  });

  test('inspects real client FROG metadata for suggested merge window',
      () async {
    final info = await MergeDataService.inspectFrogFile(
      'changes-ref/TEST 01 2026-04-01.data.frog',
    );

    expect(info.records, 139);
    expect(info.intervalSeconds, 60);
    expect(info.suggestedToleranceSeconds, 60);
    expect(
      info.firstTimestamp
          .toUtc()
          .difference(DateTime.utc(2026, 4, 1, 5, 32, 48))
          .abs(),
      lessThan(const Duration(seconds: 1)),
    );
  });

  test('can average GPS fixes inside the selected time window for FROG patches',
      () async {
    final directory = await Directory.systemTemp.createTemp('frog_mean_test_');
    addTearDown(() => directory.delete(recursive: true));

    final sourceFrog = File('${directory.path}/sample.data.frog');
    await sourceFrog.writeAsBytes(
      _frogBytes([DateTime.utc(2026, 4, 1, 5, 32, 48)]),
    );
    final gps = File('${directory.path}/gps.txt');
    await gps.writeAsString(
      'timestamp;latitude;longitude;altitude_m\n'
      '2026-04-01T11:02:38+05:30;10;20;100\n'
      '2026-04-01T11:02:58+05:30;30;40;200\n',
    );

    final result = await MergeDataService.mergeFiles(
      gpsPath: gps.path,
      sourcePath: sourceFrog.path,
      tolerance: const Duration(seconds: 30),
      matchMode: MergeMatchMode.mean,
      parameters: const {
        MergeParameter.latitude,
        MergeParameter.longitude,
        MergeParameter.altitude,
      },
    );

    final mergedGeo =
        _firstGeolocation(await File(result.outputPath).readAsBytes());
    expect(mergedGeo.latitude, closeTo(20, 0.0000001));
    expect(mergedGeo.longitude, closeTo(30, 0.0000001));
    expect(mergedGeo.altitude, closeTo(150, 0.0000001));

    final rawOutput = await File(result.rawCsvPath!).readAsString();
    expect(rawOutput, contains(',2,'));
  });

  test('merges real client external sensor FROG sample with GNSS log',
      () async {
    final directory =
        await Directory.systemTemp.createTemp('client_frog_merge_');
    addTearDown(() => directory.delete(recursive: true));

    final gps = File('changes-ref/20260401_110238841.txt');
    final sourceFrog = File('changes-ref/TEST 01 2026-04-01.data.frog');
    expect(await gps.exists(), isTrue);
    expect(await sourceFrog.exists(), isTrue);

    final result = await MergeDataService.mergeFiles(
      gpsPath: gps.path,
      sourcePath: sourceFrog.path,
      tolerance: const Duration(seconds: 1),
      parameters: const {
        MergeParameter.timestamp,
        MergeParameter.latitude,
        MergeParameter.longitude,
        MergeParameter.altitude,
        MergeParameter.speed,
        MergeParameter.bearing,
      },
      outputDirectory: directory.path,
    );

    expect(result.sourceRows, greaterThan(0));
    expect(result.matchedRows, result.sourceRows);
    expect(result.unmatchedRows, 0);
    expect(result.outputPath, startsWith(directory.path));
    expect(result.rawCsvPath, isNotNull);
    expect(result.dataCsvPath, isNotNull);
    expect(await File(result.outputPath).exists(), isTrue);
    expect(await File(result.rawCsvPath!).exists(), isTrue);
    expect(await File(result.dataCsvPath!).exists(), isTrue);

    final rawOutput = await File(result.rawCsvPath!).readAsString();
    expect(rawOutput, contains('28.340971'));
    expect(rawOutput, contains('79.403003'));
    expect(rawOutput, contains('167.83'));
  });
}

List<int> _frogBytes(List<DateTime> timestamps) {
  final builder = BytesBuilder();
  builder.add(_chunk('meas_info', [
    ...List<int>.filled(20, 0),
    10,
    ...latin1.encode('01/04/2026'),
  ]));
  builder.add(_chunk('record_settings', [
    ..._lengthPrefixed('TEST 01 2026-04-01'),
    ..._lengthPrefixed('Divyesh'),
    ..._lengthPrefixed('60'),
    ..._lengthPrefixed('01/04/2026 - 11:02:48'),
  ]));
  builder.add(_chunk('calibrationfunctions', _lengthPrefixed('CalDust 1100')));
  for (final timestamp in timestamps) {
    builder
      ..add(_chunk('geolocation', _geolocationPayload(timestamp)))
      ..add(_chunk('meas_data', _measPayload(timestamp)))
      ..add(_chunk(
          'distributions_sensorsignals', _distributionPayload(timestamp)));
  }
  return builder.takeBytes();
}

List<int> _chunk(String name, List<int> payload) {
  final nameBytes = ascii.encode(name);
  final bytes = Uint8List(8 + nameBytes.length + payload.length);
  final data = ByteData.sublistView(bytes);
  data.setUint32(0, nameBytes.length);
  bytes.setAll(4, nameBytes);
  data.setUint32(4 + nameBytes.length, payload.length);
  bytes.setAll(8 + nameBytes.length, payload);
  return bytes;
}

List<int> _geolocationPayload(DateTime timestamp) {
  final bytes = Uint8List(41);
  final data = ByteData.sublistView(bytes);
  _writeLabViewTimestamp(data, 0, timestamp);
  data
    ..setFloat64(16, -1)
    ..setFloat64(24, -1)
    ..setFloat64(32, -1);
  bytes[40] = 1;
  return bytes;
}

List<int> _measPayload(DateTime timestamp) {
  final bytes = Uint8List(128);
  final data = ByteData.sublistView(bytes);
  _writeLabViewTimestamp(data, 0, timestamp);
  for (var index = 0; index < 30; index++) {
    data.setFloat32(8 + 4 * index, index + 0.25);
  }
  return bytes;
}

List<int> _distributionPayload(DateTime timestamp) {
  final bytes = Uint8List(394 + 240 * 8);
  final data = ByteData.sublistView(bytes);
  _writeLabViewTimestamp(data, 0, timestamp);
  for (var index = 0; index < 240; index++) {
    data.setFloat64(394 + 8 * index, index / 10);
  }
  return bytes;
}

List<int> _lengthPrefixed(String value) {
  final text = latin1.encode(value);
  final bytes = Uint8List(4 + text.length);
  ByteData.sublistView(bytes).setUint32(0, text.length);
  bytes.setAll(4, text);
  return bytes;
}

void _writeLabViewTimestamp(ByteData data, int offset, DateTime timestamp) {
  final secondsSince1904 =
      timestamp.toUtc().millisecondsSinceEpoch ~/ 1000 + 2082844800;
  data
    ..setInt64(offset, secondsSince1904)
    ..setUint64(offset + 8, 0);
}

_GeoCoordinates _firstGeolocation(List<int> bytes) {
  final data = ByteData.sublistView(Uint8List.fromList(bytes));
  var offset = 0;
  while (offset < bytes.length) {
    final nameLength = data.getUint32(offset);
    offset += 4;
    final name =
        String.fromCharCodes(bytes.sublist(offset, offset + nameLength));
    offset += nameLength;
    final payloadSize = data.getUint32(offset);
    offset += 4;
    if (name == 'geolocation') {
      return _GeoCoordinates(
        data.getFloat64(offset + 16),
        data.getFloat64(offset + 24),
        data.getFloat64(offset + 32),
      );
    }
    offset += payloadSize;
  }
  throw StateError('No geolocation chunk found.');
}

class _GeoCoordinates {
  final double latitude;
  final double longitude;
  final double altitude;

  const _GeoCoordinates(this.latitude, this.longitude, this.altitude);
}
