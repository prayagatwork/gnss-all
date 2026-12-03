import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:skytrack_gps_explorer/data/logging/live_txt_logger.dart';
import 'package:skytrack_gps_explorer/domain/models/path_point.dart';

void main() {
  test('appends GPS points as readable TXT rows', () async {
    final directory = await Directory.systemTemp.createTemp('skytrack_test_');
    addTearDown(() => directory.delete(recursive: true));
    final file = File('${directory.path}/track.txt');
    await file.writeAsString(
      'timestamp;latitude;longitude;altitude_m;speed_kmh;bearing_deg;source_mode\n',
    );
    final point = PathPoint(
      timestamp: DateTime.utc(2026, 9, 20, 10, 11, 12),
      latitude: 28.613939,
      longitude: 77.209021,
      altitude: 216.4,
      speed: 12.48,
      bearing: 143.2,
      sourceMode: 'external',
    );

    await LiveTxtLogger.append(file.path, point);

    final contents = await file.readAsString();
    expect(contents, contains(_localTimestamp(point.timestamp)));
    expect(
      contents,
      contains('28.613939;77.209021;216.40;12.48;143.2;external'),
    );
  });

  test('appends GPS points as CSV rows', () async {
    final directory = await Directory.systemTemp.createTemp('skytrack_test_');
    addTearDown(() => directory.delete(recursive: true));
    final file = File('${directory.path}/track.csv');
    await file.writeAsString(
      'timestamp,latitude,longitude,altitude_m,speed_kmh,bearing_deg,source_mode\n',
    );
    final point = PathPoint(
      timestamp: DateTime.utc(2026, 9, 20, 10, 11, 12),
      latitude: 28.613939,
      longitude: 77.209021,
      altitude: 216.4,
      speed: 12.48,
      bearing: 143.2,
      sourceMode: 'device+internet',
    );

    await LiveTxtLogger.append(file.path, point, format: LiveLogFormat.csv);

    final contents = await file.readAsString();
    expect(contents, contains(_localTimestamp(point.timestamp)));
    expect(
      contents,
      contains('28.613939,77.209021,216.40,12.48,143.2,device+internet'),
    );
  });

  test('creates GPS logs in a custom storage directory', () async {
    final directory = await Directory.systemTemp.createTemp('skytrack_custom_');
    addTearDown(() => directory.delete(recursive: true));

    final path = await LiveTxtLogger.start(
      format: LiveLogFormat.csv,
      storage: GpsLogStorage.custom,
      customDirectory: directory.path,
    );

    expect(path, isNotNull);
    expect(path, startsWith(directory.path));
    expect(await File(path!).exists(), isTrue);
    expect(await File(path).readAsString(), startsWith('timestamp,latitude'));
  });
}

String _localTimestamp(DateTime timestamp) {
  final local = timestamp.toLocal();
  final offset = local.timeZoneOffset;
  final sign = offset.isNegative ? '-' : '+';
  final absOffset = offset.abs();
  String pad(int value) => value.toString().padLeft(2, '0');
  return '${local.toIso8601String()}$sign'
      '${pad(absOffset.inHours)}:'
      '${pad(absOffset.inMinutes.remainder(60))}';
}
