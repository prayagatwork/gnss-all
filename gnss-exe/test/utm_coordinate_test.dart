import 'package:flutter_test/flutter_test.dart';
import 'package:skytrack_gps_explorer/core/utm_coordinate.dart';

void main() {
  test('converts the reference location to WGS84 UTM', () {
    final coordinate = UtmCoordinate.fromLatLon(28.340754, 79.403243);

    expect(coordinate, isNotNull);
    expect(coordinate!.zoneLabel, '44 R');
    expect(coordinate.easting, closeTo(343488, 2));
    expect(coordinate.northing, closeTo(3135986, 2));
  });

  test('rejects coordinates outside the UTM latitude range', () {
    expect(UtmCoordinate.fromLatLon(85, 0), isNull);
  });
}
