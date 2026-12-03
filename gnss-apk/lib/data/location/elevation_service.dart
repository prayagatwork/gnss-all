import 'dart:convert';
import 'dart:math' as math;

import 'package:http/http.dart' as http;

class ElevationService {
  ElevationService({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;
  final Map<String, double> _cache = {};

  Future<double?> lookupMslMeters({
    required double latitude,
    required double longitude,
  }) async {
    final key = _cacheKey(latitude, longitude);
    final cached = _cache[key];
    if (cached != null) return cached;

    final uri = Uri.https(
      'api.open-elevation.com',
      '/api/v1/lookup',
      {'locations': '$latitude,$longitude'},
    );
    try {
      final response =
          await _client.get(uri).timeout(const Duration(seconds: 5));
      if (response.statusCode != 200) return null;

      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, Object?>) return null;
      final results = decoded['results'];
      if (results is! List || results.isEmpty) return null;
      final first = results.first;
      if (first is! Map<String, Object?>) return null;
      final elevation = first['elevation'];
      final value = elevation is num ? elevation.toDouble() : null;
      if (value == null || !value.isFinite) return null;

      _cache[key] = value;
      return value;
    } catch (_) {
      return null;
    }
  }

  String _cacheKey(double latitude, double longitude) {
    final roundedLat = (latitude * 10000).round() / 10000;
    final roundedLon = (longitude * 10000).round() / 10000;
    return '${roundedLat.toStringAsFixed(4)},${roundedLon.toStringAsFixed(4)}';
  }

  void close() => _client.close();
}

double? validAltitudeOrNull(double altitude) {
  if (!altitude.isFinite) return null;
  if (altitude.abs() < math.pow(10, -6)) return null;
  return altitude;
}
