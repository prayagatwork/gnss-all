import 'path_point.dart';

class SessionStatistics {
  final int pointCount;
  final double trackDistanceMeters;
  final double? minimumSpeedKmh;
  final double? maximumSpeedKmh;
  final double? averageSpeedKmh;
  final Duration totalDuration;
  final Duration movementDuration;
  final double? averageMovingSpeedKmh;

  const SessionStatistics({
    required this.pointCount,
    required this.trackDistanceMeters,
    required this.minimumSpeedKmh,
    required this.maximumSpeedKmh,
    required this.averageSpeedKmh,
    required this.totalDuration,
    required this.movementDuration,
    required this.averageMovingSpeedKmh,
  });

  factory SessionStatistics.fromPoints(
    List<PathPoint> points, {
    required double trackDistanceMeters,
    Duration? totalDurationOverride,
    Duration? movementDurationOverride,
  }) {
    if (points.isEmpty) {
      return SessionStatistics(
        pointCount: 0,
        trackDistanceMeters: trackDistanceMeters,
        minimumSpeedKmh: null,
        maximumSpeedKmh: null,
        averageSpeedKmh: null,
        totalDuration: totalDurationOverride ?? Duration.zero,
        movementDuration: movementDurationOverride ?? Duration.zero,
        averageMovingSpeedKmh: null,
      );
    }

    final speeds = points
        .map((point) => point.speed)
        .whereType<double>()
        .where((speed) => speed.isFinite && speed >= 0)
        .toList(growable: false);
    Duration movementDuration = Duration.zero;

    for (var index = 1; index < points.length; index++) {
      final previous = points[index - 1];
      final current = points[index];
      final locationChanged = previous.latitude != current.latitude ||
          previous.longitude != current.longitude;
      if (locationChanged) {
        movementDuration +=
            current.timestamp.difference(previous.timestamp).abs();
      }
    }

    final pointTotalDuration = points.length < 2
        ? Duration.zero
        : points.last.timestamp.difference(points.first.timestamp).abs();
    final totalDuration = totalDurationOverride ?? pointTotalDuration;
    movementDuration = movementDurationOverride ?? movementDuration;
    final totalHours = totalDuration.inMilliseconds / 3600000;
    final movementHours = movementDuration.inMilliseconds / 3600000;

    return SessionStatistics(
      pointCount: points.length,
      trackDistanceMeters: trackDistanceMeters,
      minimumSpeedKmh:
          speeds.isEmpty ? null : speeds.reduce((a, b) => a < b ? a : b),
      maximumSpeedKmh:
          speeds.isEmpty ? null : speeds.reduce((a, b) => a > b ? a : b),
      averageSpeedKmh:
          totalHours <= 0 ? null : trackDistanceMeters / 1000 / totalHours,
      totalDuration: totalDuration,
      movementDuration: movementDuration,
      averageMovingSpeedKmh: movementHours <= 0
          ? null
          : trackDistanceMeters / 1000 / movementHours,
    );
  }
}
