import 'dart:math' as math;

class UtmCoordinate {
  final int zone;
  final String latitudeBand;
  final double easting;
  final double northing;

  const UtmCoordinate({
    required this.zone,
    required this.latitudeBand,
    required this.easting,
    required this.northing,
  });

  String get zoneLabel => '$zone $latitudeBand';

  static UtmCoordinate? fromLatLon(double latitude, double longitude) {
    if (!latitude.isFinite ||
        !longitude.isFinite ||
        latitude < -80 ||
        latitude > 84 ||
        longitude < -180 ||
        longitude > 180) {
      return null;
    }

    var zone = ((longitude + 180) / 6).floor() + 1;
    if (longitude == 180) zone = 60;

    // Standard UTM exceptions around Norway and Svalbard.
    if (latitude >= 56 && latitude < 64 && longitude >= 3 && longitude < 12) {
      zone = 32;
    }
    if (latitude >= 72 && latitude < 84) {
      if (longitude >= 0 && longitude < 9) zone = 31;
      if (longitude >= 9 && longitude < 21) zone = 33;
      if (longitude >= 21 && longitude < 33) zone = 35;
      if (longitude >= 33 && longitude < 42) zone = 37;
    }

    const semiMajorAxis = 6378137.0;
    const eccentricitySquared = 0.00669438;
    const scale = 0.9996;
    const degreesToRadians = math.pi / 180;
    final latitudeRad = latitude * degreesToRadians;
    final longitudeRad = longitude * degreesToRadians;
    final centralMeridian = (zone - 1) * 6 - 180 + 3;
    final centralMeridianRad = centralMeridian * degreesToRadians;
    const eccentricityPrimeSquared =
        eccentricitySquared / (1 - eccentricitySquared);

    final sinLatitude = math.sin(latitudeRad);
    final cosLatitude = math.cos(latitudeRad);
    final tanLatitude = math.tan(latitudeRad);
    final radius = semiMajorAxis /
        math.sqrt(1 - eccentricitySquared * sinLatitude * sinLatitude);
    final tangentSquared = tanLatitude * tanLatitude;
    final secondEccentricity =
        eccentricityPrimeSquared * cosLatitude * cosLatitude;
    final longitudeArc = cosLatitude * (longitudeRad - centralMeridianRad);

    final meridionalArc = semiMajorAxis *
        ((1 -
                    eccentricitySquared / 4 -
                    3 * math.pow(eccentricitySquared, 2) / 64 -
                    5 * math.pow(eccentricitySquared, 3) / 256) *
                latitudeRad -
            (3 * eccentricitySquared / 8 +
                    3 * math.pow(eccentricitySquared, 2) / 32 +
                    45 * math.pow(eccentricitySquared, 3) / 1024) *
                math.sin(2 * latitudeRad) +
            (15 * math.pow(eccentricitySquared, 2) / 256 +
                    45 * math.pow(eccentricitySquared, 3) / 1024) *
                math.sin(4 * latitudeRad) -
            (35 * math.pow(eccentricitySquared, 3) / 3072) *
                math.sin(6 * latitudeRad));

    final easting = scale *
            radius *
            (longitudeArc +
                (1 - tangentSquared + secondEccentricity) *
                    math.pow(longitudeArc, 3) /
                    6 +
                (5 -
                        18 * tangentSquared +
                        tangentSquared * tangentSquared +
                        72 * secondEccentricity -
                        58 * eccentricityPrimeSquared) *
                    math.pow(longitudeArc, 5) /
                    120) +
        500000;

    var northing = scale *
        (meridionalArc +
            radius *
                tanLatitude *
                (longitudeArc * longitudeArc / 2 +
                    (5 -
                            tangentSquared +
                            9 * secondEccentricity +
                            4 * secondEccentricity * secondEccentricity) *
                        math.pow(longitudeArc, 4) /
                        24 +
                    (61 -
                            58 * tangentSquared +
                            tangentSquared * tangentSquared +
                            600 * secondEccentricity -
                            330 * eccentricityPrimeSquared) *
                        math.pow(longitudeArc, 6) /
                        720));
    if (latitude < 0) northing += 10000000;

    const bands = 'CDEFGHJKLMNPQRSTUVWXX';
    final bandIndex = ((latitude + 80) / 8).floor().clamp(0, 20);
    return UtmCoordinate(
      zone: zone,
      latitudeBand: bands[bandIndex],
      easting: easting,
      northing: northing,
    );
  }
}
