import 'package:flutter_test/flutter_test.dart';
import 'package:skytrack_gps_explorer/features/gps_session_controller.dart';

void main() {
  test('normalizes calculated bearing into compass degrees', () {
    expect(compassBearing(-15), 345);
    expect(compassBearing(360), 0);
    expect(compassBearing(725), 5);
  });

  test('reports invalid calculated bearing values', () {
    expect(compassBearingOrNull(double.nan), isNull);
    expect(
      () => compassBearing(double.infinity),
      throwsA(isA<ArgumentError>()),
    );
  });

  test('rejects missing Windows heading so GPS course can be used', () {
    expect(validHardwareHeadingOrNull(0, 0), isNull);
    expect(validHardwareHeadingOrNull(0, -1), isNull);
    expect(validHardwareHeadingOrNull(double.nan, 1), isNull);
  });

  test('accepts useful hardware heading even when accuracy is unavailable', () {
    expect(validHardwareHeadingOrNull(143.2, 0), 143.2);
    expect(validHardwareHeadingOrNull(359.9, -1), 359.9);
    expect(validHardwareHeadingOrNull(44, 5), 44);
  });
}
