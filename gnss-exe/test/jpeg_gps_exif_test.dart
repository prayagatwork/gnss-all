import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:skytrack_gps_explorer/data/snapshot/jpeg_gps_exif.dart';
import 'package:skytrack_gps_explorer/domain/models/gps_fix.dart';

void main() {
  test('injects GPS EXIF metadata into a JPEG', () {
    final jpeg = Uint8List.fromList([
      0xFF,
      0xD8,
      0xFF,
      0xDA,
      0x00,
      0x02,
      0x11,
      0x22,
      0xFF,
      0xD9,
    ]);
    final fix = GpsFix(
      receivedAtUtc: DateTime.utc(2026, 9, 22, 12, 30, 15),
      latitudeDeg: 28.613939,
      longitudeDeg: 77.209021,
      altitudeM: 216.4,
      speedKmh: 12.4,
      headingDeg: 143.2,
      accuracyM: 4.8,
    );

    final tagged = JpegGpsExif.geotag(jpeg, fix);
    final text = latin1.decode(tagged, allowInvalid: true);

    expect(tagged[0], 0xFF);
    expect(tagged[1], 0xD8);
    expect(text, contains('Exif'));
    expect(text, contains('2026:09:22'));
    expect(text, contains('GNSS geotag'));
    expect(text, contains('lat 28.613939'));
    expect(text, contains('bearing 143.2 deg'));
    expect(tagged.length, greaterThan(jpeg.length));
  });
}
