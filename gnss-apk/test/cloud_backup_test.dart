import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:skytrack_gps_explorer/data/cloud/cloud_sync_service_io.dart';
import 'package:skytrack_gps_explorer/data/logging/live_txt_logger.dart';

void main() {
  test('demo backup copies actual files, lists them, and retains originals',
      () async {
    final directory = await Directory.systemTemp.createTemp('gnss_backup_');
    addTearDown(() => directory.delete(recursive: true));
    final log = File('${directory.path}/track.txt');
    await log
        .writeAsString('timestamp;latitude;longitude\n2026-10-21;28.6;77.2\n');
    final destination = Directory('${directory.path}/demo');
    final service = CloudSyncService(
        demoMode: true,
        uploadEndpoint: '',
        demoDirectory: destination,
        filePaths: () async => [log.path]);
    addTearDown(service.close);
    final result = await service.syncFiles(storage: GpsLogStorage.temporary);
    expect(result.isDemo, isTrue);
    expect(result.uploaded, 1);
    expect(result.deleted, 0);
    expect(result.message, contains('No cloud upload'));
    expect(await log.exists(), isTrue);
    expect(await File('${destination.path}/track.txt').readAsString(),
        await log.readAsString());
    expect((await service.listDemoBackups()).single.name, 'track.txt');
    await service.syncFiles(storage: GpsLogStorage.temporary);
    expect(await service.listDemoBackups(), hasLength(1));
  });

  for (final response in [
    http.Response('unavailable', 503),
    http.Response('{"echo":true}', 200),
  ]) {
    test(
        'failed or unconfirmed remote backup keeps local data (${response.statusCode})',
        () async {
      final directory = await Directory.systemTemp.createTemp('gnss_upload_');
      addTearDown(() => directory.delete(recursive: true));
      final log = File('${directory.path}/track.txt');
      await log.writeAsString('GPS data');
      final service = CloudSyncService(
          client: MockClient((_) async => response),
          demoMode: false,
          uploadEndpoint: 'https://backup.example.test/upload',
          filePaths: () async => [log.path]);
      addTearDown(service.close);
      await expectLater(service.syncFiles(storage: GpsLogStorage.temporary),
          throwsStateError);
      expect(await log.readAsString(), 'GPS data');
    });
  }

  test('confirmed remote backup retains the original and reports success',
      () async {
    final directory = await Directory.systemTemp.createTemp('gnss_upload_');
    addTearDown(() => directory.delete(recursive: true));
    final log = File('${directory.path}/track.txt');
    await log.writeAsString('GPS data');
    final service = CloudSyncService(
        client: MockClient((request) async {
          expect(
              request.headers['Authorization'], 'Bearer scoped-upload-token');
          return http.Response(
              '{"stored":true,"objectKey":"tracks/track.txt"}', 201);
        }),
        demoMode: false,
        accessToken: 'scoped-upload-token',
        uploadEndpoint: 'https://backup.example.test/upload',
        filePaths: () async => [log.path]);
    addTearDown(service.close);
    final result = await service.syncFiles(storage: GpsLogStorage.temporary);
    expect(result.isDemo, isFalse);
    expect(result.uploaded, 1);
    expect(result.deleted, 0);
    expect(await log.exists(), isTrue);
  });
}
