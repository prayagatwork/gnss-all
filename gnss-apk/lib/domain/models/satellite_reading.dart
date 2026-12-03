class SatelliteReading {
  final String prn;
  final String system;
  final int? elevationDeg;
  final int? azimuthDeg;
  final int snr;
  final bool usedInFix;
  final DateTime observedAtUtc;
  final SatelliteReadingSource source;

  const SatelliteReading({
    required this.prn,
    required this.system,
    required this.elevationDeg,
    required this.azimuthDeg,
    required this.snr,
    required this.usedInFix,
    required this.observedAtUtc,
    required this.source,
  });

  SatelliteReading copyWith({
    bool? usedInFix,
    DateTime? observedAtUtc,
    SatelliteReadingSource? source,
  }) {
    return SatelliteReading(
      prn: prn,
      system: system,
      elevationDeg: elevationDeg,
      azimuthDeg: azimuthDeg,
      snr: snr,
      usedInFix: usedInFix ?? this.usedInFix,
      observedAtUtc: observedAtUtc ?? this.observedAtUtc,
      source: source ?? this.source,
    );
  }
}

enum SatelliteReadingSource { externalNmea, deviceGnss }
