import 'dart:convert';

import 'package:http/http.dart' as http;

class ReverseGeocoder {
  ReverseGeocoder._();

  static final Map<String, String> _cache = {};
  static DateTime? _lastRequestAt;

  static Future<String?> lookup(double latitude, double longitude) async {
    final cacheKey =
        '${latitude.toStringAsFixed(5)},${longitude.toStringAsFixed(5)}';
    final cached = _cache[cacheKey];
    if (cached != null) return cached;

    final lastRequestAt = _lastRequestAt;
    if (lastRequestAt != null) {
      final wait =
          const Duration(seconds: 1) - DateTime.now().difference(lastRequestAt);
      if (!wait.isNegative) await Future<void>.delayed(wait);
    }
    _lastRequestAt = DateTime.now();

    final uri = Uri.https('nominatim.openstreetmap.org', '/reverse', {
      'format': 'jsonv2',
      'lat': latitude.toStringAsFixed(7),
      'lon': longitude.toStringAsFixed(7),
      'zoom': '18',
      'addressdetails': '1',
    });

    try {
      final response = await http.get(
        uri,
        headers: const {
          'User-Agent': 'GNSSTrackMap/0.2',
          'Accept-Language': 'en',
        },
      ).timeout(const Duration(seconds: 10));
      if (response.statusCode != 200) return null;
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      final address = body['display_name'] as String?;
      if (address == null || address.trim().isEmpty) return null;
      _cache[cacheKey] = address.trim();
      return _cache[cacheKey];
    } catch (_) {
      return null;
    }
  }
}
