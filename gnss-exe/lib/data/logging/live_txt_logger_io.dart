import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../../domain/models/path_point.dart';

enum LiveLogFormat { txt, csv }

enum GpsLogStorage { appDocuments, temporary, custom }

class LiveTxtLogger {
  static Future<String?> start({
    LiveLogFormat format = LiveLogFormat.txt,
    GpsLogStorage storage = GpsLogStorage.appDocuments,
    String? customDirectory,
  }) async {
    final directory = await logDirectory(
      storage,
      customDirectory: customDirectory,
    );
    if (!await directory.exists()) {
      await directory.create(recursive: true);
    }

    final file = File(
      '${directory.path}/${_fileName(DateTime.now(), format)}',
    );
    await file.writeAsString(
      _header(format),
      flush: true,
    );
    return file.path;
  }

  static Future<void> append(
    String path,
    PathPoint point, {
    LiveLogFormat format = LiveLogFormat.txt,
  }) async {
    await File(path).writeAsString(
      '${point.toDelimitedString(_separator(format))}\n',
      mode: FileMode.append,
      flush: true,
    );
  }

  static Future<void> delete(String path) async {
    final file = File(path);
    if (await file.exists()) await file.delete();
  }

  static Future<Directory> logDirectory(
    GpsLogStorage storage, {
    String? customDirectory,
  }) async {
    if (storage == GpsLogStorage.custom) {
      final path = customDirectory?.trim();
      if (path == null || path.isEmpty) {
        throw const FileSystemException('Custom storage path is empty');
      }
      return Directory(path);
    }

    if (storage == GpsLogStorage.temporary) {
      return Directory('${Directory.systemTemp.path}/GNSS TrackMap/Logs');
    }

    try {
      final documents = await getApplicationDocumentsDirectory();
      return Directory('${documents.path}/GNSS TrackMap/Logs');
    } catch (_) {
      return Directory('${Directory.systemTemp.path}/GNSS TrackMap/Logs');
    }
  }

  static Future<String> logDirectoryPath(
    GpsLogStorage storage, {
    String? customDirectory,
  }) async {
    final directory = await logDirectory(
      storage,
      customDirectory: customDirectory,
    );
    return directory.path;
  }

  static String _fileName(DateTime value, LiveLogFormat format) {
    String pad(int number, [int width = 2]) =>
        number.toString().padLeft(width, '0');
    return '${pad(value.year, 4)}${pad(value.month)}${pad(value.day)}_'
        '${pad(value.hour)}${pad(value.minute)}${pad(value.second)}'
        '${pad(value.millisecond, 3)}.${format.name}';
  }

  static String _header(LiveLogFormat format) =>
      'timestamp${_separator(format)}latitude${_separator(format)}longitude'
      '${_separator(format)}altitude_m${_separator(format)}speed_kmh'
      '${_separator(format)}bearing_deg${_separator(format)}source_mode\n';

  static String _separator(LiveLogFormat format) =>
      format == LiveLogFormat.csv ? ',' : ';';
}
