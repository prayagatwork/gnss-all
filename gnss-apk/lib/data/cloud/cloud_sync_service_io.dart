import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../../core/integration_config.dart';
import '../logging/live_txt_logger.dart';
import '../logging/track_file_repository.dart';
import 'cloud_sync_models.dart';
export 'cloud_sync_models.dart';

class CloudSyncService {
  final http.Client _client;
  final Directory? _demoDirectory;
  final String _uploadEndpoint;
  final String _accessToken;
  final bool _demoMode;
  final Future<List<String>> Function()? _filePaths;

  CloudSyncService(
      {http.Client? client,
      Directory? demoDirectory,
      String? uploadEndpoint,
      String? accessToken,
      bool? demoMode,
      Future<List<String>> Function()? filePaths})
      : _client = client ?? http.Client(),
        _demoDirectory = demoDirectory,
        _uploadEndpoint =
            uploadEndpoint ?? IntegrationConfig.cloudUploadEndpoint,
        _accessToken = accessToken ?? IntegrationConfig.cloudAccessToken,
        _demoMode = demoMode ?? IntegrationConfig.demoMode,
        _filePaths = filePaths;

  Future<Directory> demoDirectory() async {
    if (_demoDirectory != null) return _demoDirectory;
    final documents = await getApplicationDocumentsDirectory();
    return Directory('${documents.path}/GNSS TrackMap/DemoCloudBackup');
  }

  Future<List<CloudBackupEntry>> listDemoBackups() async {
    final directory = await demoDirectory();
    if (!await directory.exists()) return const [];
    final entries = <CloudBackupEntry>[];
    await for (final file in directory.list()) {
      if (file is! File || file.path.endsWith('.partial')) continue;
      final stat = await file.stat();
      entries.add(CloudBackupEntry(
          name: file.uri.pathSegments.last,
          sizeBytes: stat.size,
          backedUpAtUtc: stat.modified.toUtc()));
    }
    entries.sort((a, b) => b.backedUpAtUtc.compareTo(a.backedUpAtUtc));
    return entries;
  }

  Future<CloudSyncResult> syncFiles({required GpsLogStorage storage}) async {
    final paths = <String>{};
    if (_filePaths != null) {
      paths.addAll(await _filePaths());
    } else {
      for (final option in {storage, ...GpsLogStorage.values}) {
        paths.addAll(
            (await TrackFileRepository.listWaypointLogs(storage: option))
                .map((file) => file.path));
        paths.addAll(
            (await TrackFileRepository.listTrackExports(storage: option))
                .map((file) => file.path));
      }
    }
    if (_filePaths == null) {
      final documents = await getApplicationDocumentsDirectory();
      final photos = Directory('${documents.path}/GNSS TrackMap/Photos');
      if (await photos.exists()) {
        await for (final photo in photos.list()) {
          if (photo is File && photo.path.toLowerCase().endsWith('.jpg')) {
            paths.add(photo.path);
          }
        }
      }
    }
    final remote = _uploadEndpoint.trim().isNotEmpty;
    if (!remote && !_demoMode) {
      throw StateError('Cloud storage is not configured.');
    }
    if (paths.isEmpty) {
      return CloudSyncResult(
          uploaded: 0, isDemo: !remote, message: 'No local files to back up.');
    }
    final directory = remote ? null : await demoDirectory();
    if (directory != null) await directory.create(recursive: true);
    var uploaded = 0;
    for (final path in paths) {
      final file = File(path);
      if (!await file.exists()) continue;
      if (!remote) {
        final destination = '${directory!.path}/${file.uri.pathSegments.last}';
        final partial = await file.copy('$destination.partial');
        await partial.rename(destination);
      } else {
        final endpoint = Uri.parse(_uploadEndpoint);
        if (endpoint.scheme != 'https') {
          throw StateError('The cloud upload endpoint must use HTTPS.');
        }
        final request = http.MultipartRequest('POST', endpoint)
          ..headers['X-GNSS-Client'] = 'GNSS TrackMap APK'
          ..fields['metadata'] = jsonEncode({
            'name': file.uri.pathSegments.last,
            'uploadedAtUtc': DateTime.now().toUtc().toIso8601String()
          })
          ..files.add(await http.MultipartFile.fromPath('file', path));
        if (_accessToken.isNotEmpty) {
          request.headers['Authorization'] = 'Bearer $_accessToken';
        }
        final response =
            await _client.send(request).timeout(const Duration(seconds: 60));
        final body = await response.stream
            .bytesToString()
            .timeout(const Duration(seconds: 60));
        if (response.statusCode < 200 || response.statusCode >= 300) {
          throw StateError(
              'Cloud upload failed (${response.statusCode}). Local files were kept.');
        }
        final receipt = jsonDecode(body);
        if (receipt is! Map ||
            receipt['stored'] != true ||
            receipt['objectKey'] is! String ||
            (receipt['objectKey'] as String).isEmpty) {
          throw StateError(
              'Cloud storage did not confirm a durable backup. Local files were kept.');
        }
      }
      uploaded++;
    }
    return CloudSyncResult(
        uploaded: uploaded,
        isDemo: !remote,
        message: remote
            ? 'Backed up $uploaded file(s) to cloud storage. Local files kept.'
            : 'Demo backup: $uploaded file(s) copied on this device. No cloud upload. Local files kept.');
  }

  void close() => _client.close();
}
