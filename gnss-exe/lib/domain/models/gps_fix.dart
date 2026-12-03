class GpsFix {
  final DateTime receivedAtUtc;
  final double latitudeDeg;
  final double longitudeDeg;
  final double? altitudeM;
  final double? speedKmh;
  final double? headingDeg;
  final String? bearingError;
  final double accuracyM;
  final double? altitudeAccuracyM;
  final double? speedAccuracyKmh;
  final double? headingAccuracyDeg;
  final String sourceMode;

  const GpsFix({
    required this.receivedAtUtc,
    required this.latitudeDeg,
    required this.longitudeDeg,
    required this.altitudeM,
    required this.speedKmh,
    required this.headingDeg,
    this.bearingError,
    required this.accuracyM,
    this.altitudeAccuracyM,
    this.speedAccuracyKmh,
    this.headingAccuracyDeg,
    this.sourceMode = 'device',
  });

  GpsFix copyWith({
    DateTime? receivedAtUtc,
    double? latitudeDeg,
    double? longitudeDeg,
    double? altitudeM,
    double? speedKmh,
    double? headingDeg,
    String? bearingError,
    double? accuracyM,
    double? altitudeAccuracyM,
    double? speedAccuracyKmh,
    double? headingAccuracyDeg,
    String? sourceMode,
  }) {
    return GpsFix(
      receivedAtUtc: receivedAtUtc ?? this.receivedAtUtc,
      latitudeDeg: latitudeDeg ?? this.latitudeDeg,
      longitudeDeg: longitudeDeg ?? this.longitudeDeg,
      altitudeM: altitudeM ?? this.altitudeM,
      speedKmh: speedKmh ?? this.speedKmh,
      headingDeg: headingDeg ?? this.headingDeg,
      bearingError: bearingError ?? this.bearingError,
      accuracyM: accuracyM ?? this.accuracyM,
      altitudeAccuracyM: altitudeAccuracyM ?? this.altitudeAccuracyM,
      speedAccuracyKmh: speedAccuracyKmh ?? this.speedAccuracyKmh,
      headingAccuracyDeg: headingAccuracyDeg ?? this.headingAccuracyDeg,
      sourceMode: sourceMode ?? this.sourceMode,
    );
  }
}
