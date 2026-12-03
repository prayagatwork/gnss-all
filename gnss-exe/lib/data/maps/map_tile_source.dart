class MapTileSource {
  static const urlTemplate = 'https://tile.openstreetmap.de/{z}/{x}/{y}.png';
  static const subdomains = <String>[];
  static const attribution = 'OpenStreetMap contributors';
  static const userAgent = 'GNSS TrackMap/0.2 (field survey app; map viewer)';
  static const allowsOfflineDownload = true;

  static Uri tileUri({
    required int zoom,
    required int x,
    required int y,
  }) {
    return Uri.https(
      'tile.openstreetmap.de',
      '/$zoom/$x/$y.png',
    );
  }
}
