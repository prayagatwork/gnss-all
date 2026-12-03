class PathPoint {
  final DateTime timestamp;
  final double latitude;
  final double longitude;
  final double? altitude;
  final double? speed;
  final double? bearing;
  final String sourceMode;

  PathPoint({
    required this.timestamp,
    required this.latitude,
    required this.longitude,
    required this.altitude,
    required this.speed,
    required this.bearing,
    this.sourceMode = 'device',
  });

  String toLogString() => '${_localIsoTimestamp()};'
      '${latitude.toStringAsFixed(6)};'
      '${longitude.toStringAsFixed(6)};'
      '${altitude?.toStringAsFixed(2) ?? ''};'
      '${speed?.toStringAsFixed(2) ?? ''};'
      '${bearing?.toStringAsFixed(1) ?? ''};'
      '$sourceMode';

  String toDelimitedString(String separator) => '${_localIsoTimestamp()}'
      '$separator${latitude.toStringAsFixed(6)}'
      '$separator${longitude.toStringAsFixed(6)}'
      '$separator${altitude?.toStringAsFixed(2) ?? ''}'
      '$separator${speed?.toStringAsFixed(2) ?? ''}'
      '$separator${bearing?.toStringAsFixed(1) ?? ''}'
      '$separator$sourceMode';

  String _localIsoTimestamp() {
    final local = timestamp.toLocal();
    final offset = local.timeZoneOffset;
    final sign = offset.isNegative ? '-' : '+';
    final absOffset = offset.abs();
    String pad(int value, [int width = 2]) =>
        value.toString().padLeft(width, '0');
    return '${local.toIso8601String()}$sign'
        '${pad(absOffset.inHours)}:'
        '${pad(absOffset.inMinutes.remainder(60))}';
  }
}
