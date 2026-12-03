import 'dart:io';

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
}
