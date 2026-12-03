import 'dart:io';
import 'dart:math' as math;

import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'package:path_provider/path_provider.dart';

import 'map_tile_source.dart';

class OfflineTileDownloadResult {
  final int downloaded;
  final int skipped;
  final int failed;

  const OfflineTileDownloadResult({
    required this.downloaded,
    required this.skipped,
    required this.failed,
  });

  int get total => downloaded + skipped + failed;
}

class OfflineTileStore {
  OfflineTileStore({http.Client? client}) : _client = client ?? http.Client();

  static const minZoom = 12;
  static const maxZoom = 19;
  static const userAgent = MapTileSource.userAgent;

  final http.Client _client;

  Future<Directory> rootDirectory() async {
    try {
      final documents = await getApplicationDocumentsDirectory();
      return Directory(
        '${documents.path}/GNSS TrackMap/OfflineTiles/osm_de',
      );
    } catch (_) {
      return Directory(
        '${Directory.systemTemp.path}/GNSS TrackMap/OfflineTiles/osm_de',
      );
    }
  }

  Future<String> urlTemplate() async {
    final root = await rootDirectory();
    return '${root.path}/{z}/{x}/{y}.png';
  }

  Future<String> fallbackTilePath() async {
    final root = await rootDirectory();
    final file = File('${root.path}/fallback/transparent.png');
    if (!await file.exists()) {
      await file.parent.create(recursive: true);
      await file.writeAsBytes(_transparentPngBytes, flush: true);
    }
    return file.path;
  }

  Future<OfflineTileDownloadResult> downloadBounds({
    required double minLatitude,
    required double minLongitude,
    required double maxLatitude,
    required double maxLongitude,
    int minZoom = OfflineTileStore.minZoom,
    int maxZoom = OfflineTileStore.maxZoom,
  }) async {
    final root = await rootDirectory();
    if (!await root.exists()) await root.create(recursive: true);

    var downloaded = 0;
    var skipped = 0;
    var failed = 0;
    for (var zoom = minZoom; zoom <= maxZoom; zoom++) {
      final northWest = _tileFor(
        latitude: maxLatitude,
        longitude: minLongitude,
        zoom: zoom,
      );
      final southEast = _tileFor(
        latitude: minLatitude,
        longitude: maxLongitude,
        zoom: zoom,
      );
      final minX = math.min(northWest.x, southEast.x);
      final maxX = math.max(northWest.x, southEast.x);
      final minY = math.min(northWest.y, southEast.y);
      final maxY = math.max(northWest.y, southEast.y);

      for (var x = minX; x <= maxX; x++) {
        for (var y = minY; y <= maxY; y++) {
          final file = File('${root.path}/$zoom/$x/$y.png');
          if (await file.exists()) {
            skipped++;
            continue;
          }
          try {
            final uri = MapTileSource.tileUri(zoom: zoom, x: x, y: y);
            final response = await _client.get(uri, headers: {
              'User-Agent': userAgent,
            }).timeout(const Duration(seconds: 8));
            if (_isUsableTileResponse(response)) {
              await file.parent.create(recursive: true);
              await file.writeAsBytes(response.bodyBytes, flush: true);
              downloaded++;
            } else {
              if (await file.exists()) await file.delete();
              failed++;
            }
          } catch (_) {
            failed++;
          }
        }
      }
    }

    return OfflineTileDownloadResult(
      downloaded: downloaded,
      skipped: skipped,
      failed: failed,
    );
  }

  Future<OfflineTileDownloadResult?> downloadJourney(
    List<LatLng> points,
  ) async {
    if (points.isEmpty) return null;

    var minLatitude = points.first.latitude;
    var maxLatitude = points.first.latitude;
    var minLongitude = points.first.longitude;
    var maxLongitude = points.first.longitude;
    for (final point in points.skip(1)) {
      minLatitude = math.min(minLatitude, point.latitude);
      maxLatitude = math.max(maxLatitude, point.latitude);
      minLongitude = math.min(minLongitude, point.longitude);
      maxLongitude = math.max(maxLongitude, point.longitude);
    }

    const padding = 0.01;
    return downloadBounds(
      minLatitude: (minLatitude - padding).clamp(-85.0511, 85.0511),
      maxLatitude: (maxLatitude + padding).clamp(-85.0511, 85.0511),
      minLongitude: (minLongitude - padding).clamp(-180.0, 180.0),
      maxLongitude: (maxLongitude + padding).clamp(-180.0, 180.0),
    );
  }

  Future<OfflineTileDownloadResult> downloadRadius({
    required double latitude,
    required double longitude,
    required double radiusKm,
  }) {
    final latitudeDelta = radiusKm / 111.32;
    final latitudeRadians = latitude * math.pi / 180;
    final longitudeScale = math.cos(latitudeRadians).abs().clamp(0.01, 1.0);
    final longitudeDelta = radiusKm / (111.32 * longitudeScale);

    return downloadBounds(
      minLatitude: (latitude - latitudeDelta).clamp(-85.0511, 85.0511),
      maxLatitude: (latitude + latitudeDelta).clamp(-85.0511, 85.0511),
      minLongitude: (longitude - longitudeDelta).clamp(-180.0, 180.0),
      maxLongitude: (longitude + longitudeDelta).clamp(-180.0, 180.0),
    );
  }

  void close() => _client.close();

  bool _isUsableTileResponse(http.Response response) {
    if (response.statusCode != 200 || response.bodyBytes.isEmpty) {
      return false;
    }
    final contentType = response.headers['content-type'] ?? '';
    if (!contentType.toLowerCase().startsWith('image/')) return false;
    final lowerBodyStart = String.fromCharCodes(
      response.bodyBytes.take(256),
    ).toLowerCase();
    return !lowerBodyStart.contains('access blocked') &&
        !lowerBodyStart.contains('forbidden') &&
        !lowerBodyStart.contains('<html');
  }

  _Tile _tileFor({
    required double latitude,
    required double longitude,
    required int zoom,
  }) {
    final latRad = latitude * math.pi / 180;
    final tiles = 1 << zoom;
    final x = ((longitude + 180) / 360 * tiles).floor().clamp(0, tiles - 1);
    final y =
        ((1 - math.log(math.tan(latRad) + 1 / math.cos(latRad)) / math.pi) /
                2 *
                tiles)
            .floor()
            .clamp(0, tiles - 1);
    return _Tile(x, y);
  }
}

const _transparentPngBytes = [
  0x89,
  0x50,
  0x4E,
  0x47,
  0x0D,
  0x0A,
  0x1A,
  0x0A,
  0x00,
  0x00,
  0x00,
  0x0D,
  0x49,
  0x48,
  0x44,
  0x52,
  0x00,
  0x00,
  0x00,
  0x01,
  0x00,
  0x00,
  0x00,
  0x01,
  0x08,
  0x06,
  0x00,
  0x00,
  0x00,
  0x1F,
  0x15,
  0xC4,
  0x89,
  0x00,
  0x00,
  0x00,
  0x0A,
  0x49,
  0x44,
  0x41,
  0x54,
  0x78,
  0x9C,
  0x63,
  0x00,
  0x01,
  0x00,
  0x00,
  0x05,
  0x00,
  0x01,
  0x0D,
  0x0A,
  0x2D,
  0xB4,
  0x00,
  0x00,
  0x00,
  0x00,
  0x49,
  0x45,
  0x4E,
  0x44,
  0xAE,
  0x42,
  0x60,
  0x82,
];

class _Tile {
  final int x;
  final int y;

  const _Tile(this.x, this.y);
}
