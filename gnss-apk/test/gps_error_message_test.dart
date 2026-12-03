import 'package:flutter_test/flutter_test.dart';
import 'package:skytrack_gps_explorer/core/gps_error_message.dart';

void main() {
  test('explains a missing Linux GeoClue service', () {
    final message = gpsErrorMessage(
      Exception(
        'org.freedesktop.DBus.Error.ServiceUnknown: '
        'The name org.freedesktop.GeoClue2 was not provided',
      ),
    );

    expect(message, contains('GeoClue'));
    expect(message, contains('Install and start'));
    expect(message, isNot(contains('org.freedesktop')));
  });

  test('keeps useful context for other GPS failures', () {
    final message = gpsErrorMessage(Exception('location timed out'));

    expect(message, contains('Could not start device GPS'));
    expect(message, contains('location timed out'));
  });
}
