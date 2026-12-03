import 'dart:convert';
import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../domain/models/path_point.dart';
import 'live_txt_logger.dart';

class TrackFileEntry {
  final String path;
  final String name;
  final int sizeBytes;
  final DateTime modifiedAt;
  final TrackFileKind kind;

  const TrackFileEntry({
    required this.path,
    required this.name,
    required this.sizeBytes,
    required this.modifiedAt,
    required this.kind,
  });
}

enum TrackFileKind { waypointLog, trackExport }

class TrackFileRepository {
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

  static Future<List<TrackFileEntry>> listWaypointLogs({
    GpsLogStorage storage = GpsLogStorage.appDocuments,
    String? customDirectory,
  }) {
    return _listFiles(
      storage: storage,
      customDirectory: customDirectory,
      extensions: const {'.txt', '.csv'},
      kind: TrackFileKind.waypointLog,
    );
  }

  static Future<List<TrackFileEntry>> listTrackExports({
    GpsLogStorage storage = GpsLogStorage.appDocuments,
    String? customDirectory,
  }) {
    return _listFiles(
      storage: storage,
      customDirectory: customDirectory,
      extensions: const {'.kml', '.kpz'},
      kind: TrackFileKind.trackExport,
    );
  }

  static Future<void> writeTrackExports({
    required String logPath,
    required List<PathPoint> points,
  }) async {
    if (points.isEmpty) return;

    final basePath = p.withoutExtension(logPath);
    final kml = _kmlDocument(points);
    await File('$basePath.kml').writeAsString(kml, flush: true);

    final archive = Archive()
      ..addFile(
        ArchiveFile.string(
          'doc.kml',
          kml,
        ),
      );
    final encoded = ZipEncoder().encode(archive);
    await File('$basePath.kpz').writeAsBytes(encoded, flush: true);
  }

  static Future<void> deleteCompanionExports(String logPath) async {
    final basePath = p.withoutExtension(logPath);
    for (final extension in const ['.kml', '.kpz']) {
      final file = File('$basePath$extension');
      if (await file.exists()) await file.delete();
    }
  }

  static Future<List<PathPoint>> readWaypointLog(String path) async {
    final file = File(path);
    if (!await file.exists()) return const [];

    final extension = p.extension(path).toLowerCase();
    final separator = extension == '.csv' ? ',' : ';';
    final lines = await file.readAsLines();
    final points = <PathPoint>[];
    for (final line in lines.skip(1)) {
      final trimmed = line.trim();
      if (trimmed.isEmpty) continue;
      final columns = trimmed.split(separator);
      if (columns.length < 6) continue;
      final timestamp = DateTime.tryParse(columns[0]);
      final latitude = double.tryParse(columns[1]);
      final longitude = double.tryParse(columns[2]);
      if (timestamp == null || latitude == null || longitude == null) continue;
      points.add(
        PathPoint(
          timestamp: timestamp,
          latitude: latitude,
          longitude: longitude,
          altitude: double.tryParse(columns[3]),
          speed: double.tryParse(columns[4]),
          bearing: double.tryParse(columns[5]),
          sourceMode: columns.length > 6 && columns[6].trim().isNotEmpty
              ? columns[6].trim()
              : 'unknown',
        ),
      );
    }
    return points;
  }

  static Future<List<TrackFileEntry>> _listFiles({
    required GpsLogStorage storage,
    required String? customDirectory,
    required Set<String> extensions,
    required TrackFileKind kind,
  }) async {
    final directory = await logDirectory(
      storage,
      customDirectory: customDirectory,
    );
    if (!await directory.exists()) return const [];

    final entries = <TrackFileEntry>[];
    await for (final entity in directory.list(followLinks: false)) {
      if (entity is! File) continue;
      final extension = p.extension(entity.path).toLowerCase();
      if (!extensions.contains(extension)) continue;

      final stat = await entity.stat();
      entries.add(
        TrackFileEntry(
          path: entity.path,
          name: p.basename(entity.path),
          sizeBytes: stat.size,
          modifiedAt: stat.modified,
          kind: kind,
        ),
      );
    }
    entries.sort((a, b) => b.modifiedAt.compareTo(a.modifiedAt));
    return entries;
  }

  static String _kmlDocument(List<PathPoint> points) {
    final coordinates = points.map((point) {
      final altitude = point.altitude ?? 0;
      return '${point.longitude.toStringAsFixed(8)},'
          '${point.latitude.toStringAsFixed(8)},'
          '${altitude.toStringAsFixed(2)}';
    }).join(' ');

    final placemarks = points.indexed.map((entry) {
      final index = entry.$1 + 1;
      final point = entry.$2;
      return '''
    <Placemark>
      <name>Waypoint $index</name>
      <description>${_escapeXml(point.toDelimitedString(';'))}</description>
      <Point>
        <coordinates>${point.longitude.toStringAsFixed(8)},${point.latitude.toStringAsFixed(8)},${(point.altitude ?? 0).toStringAsFixed(2)}</coordinates>
      </Point>
    </Placemark>''';
    }).join('\n');

    return '''<?xml version="1.0" encoding="UTF-8"?>
<kml xmlns="http://www.opengis.net/kml/2.2">
  <Document>
    <name>GNSS TrackMap</name>
    <Placemark>
      <name>Track</name>
      <LineString>
        <tessellate>1</tessellate>
        <altitudeMode>absolute</altitudeMode>
        <coordinates>$coordinates</coordinates>
      </LineString>
    </Placemark>
$placemarks
  </Document>
</kml>
''';
  }

  static String _escapeXml(String value) => const HtmlEscape().convert(value);
}
