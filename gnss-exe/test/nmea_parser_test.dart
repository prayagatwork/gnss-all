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
}
