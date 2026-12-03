import '../../domain/models/gps_fix.dart';

class NmeaParser {
  double? _latitudeDeg;
  double? _longitudeDeg;
  double? _altitudeM;
  double? _accuracyM;
  double? _speedKmh;
  double? _headingDeg;
  DateTime? _dateUtc;
  DateTime? _timeUtc;

  GpsFix? addSentence(String sentence) {
    final trimmed = sentence.trim();
    final start = trimmed.indexOf(r'$');
    if (trimmed.isEmpty || start < 0) return null;
    final nmea = trimmed.substring(start);
    if (!_hasValidChecksum(nmea)) return null;

    final body =
        nmea.substring(1, nmea.contains('*') ? nmea.indexOf('*') : null);
    final fields = body.split(',');
    if (fields.isEmpty) return null;

    final type = fields.first;
    if (type.endsWith('GGA')) {
      _parseGga(fields);
    } else if (type.endsWith('RMC')) {
      _parseRmc(fields);
    } else {
      return null;
    }

    final latitude = _latitudeDeg;
    final longitude = _longitudeDeg;
    if (latitude == null || longitude == null) return null;

    return GpsFix(
      receivedAtUtc: _fixTimestamp(),
      latitudeDeg: latitude,
      longitudeDeg: longitude,
      altitudeM: _altitudeM,
      speedKmh: _speedKmh,
      headingDeg: _headingDeg,
      accuracyM: _accuracyM ?? 5,
      sourceMode: 'external',
    );
  }

  void _parseGga(List<String> fields) {
    if (fields.length < 10) return;
    final quality = int.tryParse(fields[6]) ?? 0;
    if (quality <= 0) return;

    final latitude = _coordinate(fields[2], fields[3]);
    final longitude = _coordinate(fields[4], fields[5]);
    if (latitude == null || longitude == null) return;

    _timeUtc = _parseUtcTime(fields[1], _dateUtc);
    _latitudeDeg = latitude;
    _longitudeDeg = longitude;
    _accuracyM = _accuracyFromHdop(fields[8]);
    _altitudeM = double.tryParse(fields[9]);
  }

  void _parseRmc(List<String> fields) {
    if (fields.length < 10 || fields[2] != 'A') return;

    final latitude = _coordinate(fields[3], fields[4]);
    final longitude = _coordinate(fields[5], fields[6]);
    if (latitude == null || longitude == null) return;

    _dateUtc = _parseUtcDate(fields[9]);
    _timeUtc = _parseUtcTime(fields[1], _dateUtc);
    _latitudeDeg = latitude;
    _longitudeDeg = longitude;

    final speedKnots = double.tryParse(fields[7]);
    _speedKmh = speedKnots == null ? null : speedKnots * 1.852;

    final course = double.tryParse(fields[8]);
    _headingDeg = course == null ? null : _compassBearingOrNull(course);
  }

  DateTime _fixTimestamp() {
    final time = _timeUtc;
    if (time == null || time.year < 2000) return DateTime.now().toUtc();
    return time;
  }

  static bool _hasValidChecksum(String sentence) {
    final marker = sentence.indexOf('*');
    if (marker < 0) return true;
    if (marker + 3 > sentence.length) return false;

    final expected = int.tryParse(
      sentence.substring(marker + 1, marker + 3),
      radix: 16,
    );
    if (expected == null) return false;

    var actual = 0;
    for (var i = 1; i < marker; i++) {
      actual ^= sentence.codeUnitAt(i);
    }
    return actual == expected;
  }

  static double? _coordinate(String raw, String hemisphere) {
    if (raw.isEmpty || hemisphere.isEmpty) return null;

    final dot = raw.indexOf('.');
    final split = (dot < 0 ? raw.length : dot) - 2;
    if (split <= 0 || split >= raw.length) return null;

    final degrees = double.tryParse(raw.substring(0, split));
    final minutes = double.tryParse(raw.substring(split));
    if (degrees == null || minutes == null) return null;

    final value = degrees + minutes / 60;
    return switch (hemisphere) {
      'N' || 'E' => value,
      'S' || 'W' => -value,
      _ => null,
    };
  }

  static double? _accuracyFromHdop(String raw) {
    final hdop = double.tryParse(raw);
    if (hdop == null || !hdop.isFinite || hdop <= 0) return null;
    return hdop * 5;
  }

  static DateTime? _parseUtcDate(String raw) {
    if (raw.length != 6) return null;
    final day = int.tryParse(raw.substring(0, 2));
    final month = int.tryParse(raw.substring(2, 4));
    final year = int.tryParse(raw.substring(4, 6));
    if (day == null || month == null || year == null) return null;
    return DateTime.utc(2000 + year, month, day);
  }

  static DateTime? _parseUtcTime(String raw, DateTime? date) {
    if (raw.length < 6) return null;
    final hour = int.tryParse(raw.substring(0, 2));
    final minute = int.tryParse(raw.substring(2, 4));
    final second = int.tryParse(raw.substring(4, 6));
    if (hour == null || minute == null || second == null) return null;

    var millisecond = 0;
    final dot = raw.indexOf('.');
    if (dot >= 0 && dot + 1 < raw.length) {
      final fraction = raw.substring(dot + 1).padRight(3, '0');
      millisecond = int.tryParse(fraction.substring(0, 3)) ?? 0;
    }

    final safeDate = date ?? DateTime.now().toUtc();
    return DateTime.utc(
      safeDate.year,
      safeDate.month,
      safeDate.day,
      hour,
      minute,
      second,
      millisecond,
    );
  }

  static double? _compassBearingOrNull(double value) {
    if (!value.isFinite) return null;
    final bearing = value % 360;
    return bearing < 0 ? bearing + 360 : bearing;
  }
}
