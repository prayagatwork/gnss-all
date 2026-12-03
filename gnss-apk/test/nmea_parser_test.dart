import 'package:flutter_test/flutter_test.dart';
import 'package:skytrack_gps_explorer/data/location/nmea_parser.dart';

void main() {
  test('parses RMC location, speed, heading, and timestamp', () {
    final fix = NmeaParser().addSentence(
      r'$GPRMC,092751.000,A,5321.6802,N,00630.3372,W,0.06,31.66,280511,,,A*46',
    );

    expect(fix, isNotNull);
    expect(fix!.receivedAtUtc, DateTime.utc(2011, 5, 28, 9, 27, 51));
    expect(fix.latitudeDeg, closeTo(53.3613367, 0.000001));
    expect(fix.longitudeDeg, closeTo(-6.50562, 0.000001));
    expect(fix.speedKmh, closeTo(0.11112, 0.00001));
    expect(fix.headingDeg, closeTo(31.66, 0.001));
  });

  test('combines GGA altitude and HDOP accuracy with position', () {
    final fix = NmeaParser().addSentence(
      r'$GPGGA,123519,4807.038,N,01131.000,E,1,08,0.9,545.4,M,46.9,M,,*47',
    );

    expect(fix, isNotNull);
    expect(fix!.latitudeDeg, closeTo(48.1173, 0.000001));
    expect(fix.longitudeDeg, closeTo(11.5166667, 0.000001));
    expect(fix.altitudeM, 545.4);
    expect(fix.accuracyM, closeTo(4.5, 0.001));
  });

  test('rejects invalid checksum', () {
    final fix = NmeaParser().addSentence(
      r'$GPGGA,123519,4807.038,N,01131.000,E,1,08,0.9,545.4,M,46.9,M,,*00',
    );

    expect(fix, isNull);
  });

  test('parses timestamp-prefixed diagnostic capture lines', () {
    final parser = NmeaParser();

    parser.addSentence(
      r'12:19:16.060 $GNRMC,064916.000,A,2832.290866,N,07712.419436,E,1.50,301.13,081026,,,A,V*09',
    );
    final fix = parser.addSentence(
      r'12:19:16.127 $GNGGA,064916.000,2832.290866,N,07712.419436,E,1,12,1.00,209.716,M,-36.157,M,,*5A',
    );

    expect(fix, isNotNull);
    expect(fix!.receivedAtUtc, DateTime.utc(2026, 10, 8, 6, 49, 16));
    expect(fix.latitudeDeg, closeTo(28.5381811, 0.000001));
    expect(fix.longitudeDeg, closeTo(77.2069906, 0.000001));
    expect(fix.altitudeM, 209.716);
    expect(fix.speedKmh, closeTo(2.778, 0.001));
    expect(fix.headingDeg, closeTo(301.13, 0.001));
  });

  test('parses GSV satellites for external receiver skyplot', () {
    final parser = NmeaParser()
      ..addSentence(r'$GPGSA,A,3,07,11,16,,,,,,,,,,1.8,1.0,1.5')
      ..addSentence(r'$GPGSV,1,1,03,07,62,138,45,11,55,215,42,16,28,302,35');

    expect(parser.satellites, hasLength(3));
    expect(parser.satellites.first.prn, '07');
    expect(parser.satellites.first.system, 'GPS');
    expect(parser.satellites.first.usedInFix, isTrue);
    expect(parser.satellites.first.snr, 45);
  });

  test('timestamp prefixes preserve satellite telemetry', () {
    final parser = NmeaParser()
      ..addSentence(r'12:19:16.060 $GPGSA,A,3,07,11,16,,,,,,,,,,1.8,1.0,1.5')
      ..addSentence(
        r'12:19:16.127 $GPGSV,1,1,03,07,62,138,45,11,55,215,42,16,28,302,35',
      );

    expect(parser.satellites, hasLength(3));
    expect(parser.satellites.first.usedInFix, isTrue);
    expect(parser.satellites.first.snr, 45);
  });

  test('timestamp prefixes do not bypass checksum validation', () {
    final fix = NmeaParser().addSentence(
      r'12:19:16.127 $GPGGA,123519,4807.038,N,01131.000,E,1,08,0.9,545.4,M,46.9,M,,*00',
    );

    expect(fix, isNull);
  });

  test('L89 NMEA 4.10 keeps system IDs, QZSS and NavIC telemetry separate', () {
    // Quectel L89 R2.0 protocol specification, sections 2.2.3 and 2.2.4.
    final parser = NmeaParser()
      ..addSentence(
          r'$GNGSA,A,3,195,21,194,07,08,199,01,30,27,16,09,,0.70,0.46,0.53,1*37')
      ..addSentence(
          r'$GNGSA,A,3,01,33,26,31,12,04,09,13,,,,,0.70,0.46,0.53,3*0B')
      ..addSentence(r'$GNGSA,A,3,04,03,,,,,,,,,,,0.70,0.46,0.53,6*02')
      ..addSentence(
          r'$GPGSV,5,1,17,195,70,093,41,21,64,125,40,194,64,095,37,07,62,292,49,1*61')
      ..addSentence(
          r'$GAGSV,2,1,08,01,63,055,46,33,57,170,45,26,55,065,45,31,40,318,44*6A')
      ..addSentence(
          r'$GIGSV,2,1,05,04,83,208,39,03,36,231,34,02,24,279,32,07,,,37*52');
    final satellites = parser.satellites;
    expect(satellites.where((s) => s.system == 'QZSS'), hasLength(2));
    expect(
        satellites
            .singleWhere((s) => s.system == 'GPS' && s.prn == '07')
            .usedInFix,
        isTrue);
    expect(
        satellites
            .singleWhere((s) => s.system == 'Galileo' && s.prn == '01')
            .usedInFix,
        isTrue);
    expect(
        satellites
            .singleWhere((s) => s.system == 'NavIC' && s.prn == '04')
            .usedInFix,
        isTrue);
    final unknownPosition =
        satellites.singleWhere((s) => s.system == 'NavIC' && s.prn == '07');
    expect(unknownPosition.elevationDeg, isNull);
    expect(unknownPosition.azimuthDeg, isNull);
    expect(unknownPosition.snr, 37);
  });

  test('invalid new fixes do not re-emit a cached valid position', () {
    final parser = NmeaParser();
    parser.addSentence(
        r'$GPGGA,123519,4807.038,N,01131.000,E,1,08,0.9,545.4,M,46.9,M,,*47');
    expect(parser.addSentence(r'$GPGGA,123520,,,,,0,00,,,,,,'), isNull);
    expect(parser.addSentence(r'$GPRMC,123520,V,,,,,,,211026,,,N'), isNull);
  });
}
