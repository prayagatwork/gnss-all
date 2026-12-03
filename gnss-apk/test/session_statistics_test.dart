import 'package:flutter_test/flutter_test.dart';
import 'package:skytrack_gps_explorer/domain/models/path_point.dart';
import 'package:skytrack_gps_explorer/domain/models/session_statistics.dart';

void main() {
  test('calculates recorded and moving statistics separately', () {
    final start = DateTime.utc(2026, 9, 20, 10);
    final points = [
      _point(start, latitude: 10, longitude: 20, speed: 0),
      _point(
        start.add(const Duration(seconds: 10)),
        latitude: 10,
        longitude: 20,
        speed: 0,
      ),
      _point(
        start.add(const Duration(seconds: 20)),
        latitude: 10.001,
        longitude: 20,
        speed: 18,
      ),
      _point(
        start.add(const Duration(seconds: 50)),
        latitude: 10.002,
        longitude: 20,
        speed: 36,
      ),
    ];

    final statistics = SessionStatistics.fromPoints(
      points,
      trackDistanceMeters: 500,
    );

    expect(statistics.pointCount, 4);
    expect(statistics.minimumSpeedKmh, 0);
    expect(statistics.maximumSpeedKmh, 36);
    expect(statistics.averageSpeedKmh, closeTo(36, 0.001));
    expect(statistics.totalDuration, const Duration(seconds: 50));
    expect(statistics.movementDuration, const Duration(seconds: 40));
    expect(statistics.averageMovingSpeedKmh, closeTo(45, 0.001));
  });

  test('returns empty values when no path has been recorded', () {
    final statistics = SessionStatistics.fromPoints(
      const [],
      trackDistanceMeters: 0,
    );

    expect(statistics.pointCount, 0);
    expect(statistics.minimumSpeedKmh, isNull);
    expect(statistics.maximumSpeedKmh, isNull);
    expect(statistics.averageSpeedKmh, isNull);
    expect(statistics.totalDuration, Duration.zero);
    expect(statistics.movementDuration, Duration.zero);
    expect(statistics.averageMovingSpeedKmh, isNull);
  });

  test('uses track distance and duration for average speed', () {
    final start = DateTime.utc(2026, 9, 20, 10);
    final points = [
      _point(start, latitude: 10, longitude: 20, speed: 4900),
      _point(
        start.add(const Duration(seconds: 24)),
        latitude: 10,
        longitude: 20,
        speed: 5000,
      ),
    ];

    final statistics = SessionStatistics.fromPoints(
      points,
      trackDistanceMeters: 0,
      totalDurationOverride: const Duration(seconds: 24),
    );

    expect(statistics.pointCount, 2);
    expect(statistics.totalDuration, const Duration(seconds: 24));
    expect(statistics.averageSpeedKmh, 0);
  });
}

PathPoint _point(
  DateTime timestamp, {
  required double latitude,
  required double longitude,
  required double speed,
}) {
  return PathPoint(
    timestamp: timestamp,
    latitude: latitude,
    longitude: longitude,
    altitude: 100,
    speed: speed,
    bearing: 90,
  );
}
