import '../../domain/models/gps_fix.dart';
import '../../domain/models/satellite_reading.dart';

class NmeaParser {
  double? _latitudeDeg;
  double? _longitudeDeg;
  double? _altitudeM;
  double? _accuracyM;
  double? _speedKmh;
  double? _headingDeg;
  final Map<String, Set<String>> _activeBySystem = {};
  final Map<String, Map<int, List<SatelliteReading>>> _gsvCycles = {};
  int satelliteRevision = 0;
  static const satelliteMaxAge = Duration(seconds: 10);
  List<SatelliteReading> _satellites = const [];
  DateTime? _dateUtc;
  DateTime? _timeUtc;

  List<SatelliteReading> get satellites => _satellites
      .where((satellite) =>
          DateTime.now().toUtc().difference(satellite.observedAtUtc) <
          satelliteMaxAge)
      .toList(growable: false);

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
      if (!_parseGga(fields)) return null;
    } else if (type.endsWith('RMC')) {
      if (!_parseRmc(fields)) return null;
    } else if (type.endsWith('GSA')) {
      _parseGsa(type, fields);
      return null;
    } else if (type.endsWith('GSV')) {
      _parseGsv(type, fields);
      return null;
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

  bool _parseGga(List<String> fields) {
    if (fields.length < 10) return false;
    final quality = int.tryParse(fields[6]) ?? 0;
    if (quality <= 0) return false;

    final latitude = _coordinate(fields[2], fields[3]);
    final longitude = _coordinate(fields[4], fields[5]);
    if (latitude == null || longitude == null) return false;

    _timeUtc = _parseUtcTime(fields[1], _dateUtc);
    _latitudeDeg = latitude;
    _longitudeDeg = longitude;
    _accuracyM = _accuracyFromHdop(fields[8]);
    _altitudeM = double.tryParse(fields[9]);
    return true;
  }

  bool _parseRmc(List<String> fields) {
    if (fields.length < 10 || fields[2] != 'A') return false;

    final latitude = _coordinate(fields[3], fields[4]);
    final longitude = _coordinate(fields[5], fields[6]);
    if (latitude == null || longitude == null) return false;

    _dateUtc = _parseUtcDate(fields[9]);
    _timeUtc = _parseUtcTime(fields[1], _dateUtc);
    _latitudeDeg = latitude;
    _longitudeDeg = longitude;

    final speedKnots = double.tryParse(fields[7]);
    _speedKmh = speedKnots == null ? null : speedKnots * 1.852;

    final course = double.tryParse(fields[8]);
    _headingDeg = course == null ? null : _compassBearingOrNull(course);
    return true;
  }

  bool _isUsed(String system, String prn) => (_activeBySystem[system] ??
          (system == 'QZSS' || system == 'SBAS'
              ? _activeBySystem['GPS']
              : null) ??
          _activeBySystem['Mixed'] ??
          const <String>{})
      .contains(prn);

  void _parseGsa(String sentenceType, List<String> fields) {
    if (fields.length < 15) return;
    // L89 NMEA 4.10 sends separate GNGSA sentences with a system ID.
    final system = fields.length > 18
        ? switch (fields[18]) {
            '1' => 'GPS',
            '2' => 'GLONASS',
            '3' => 'Galileo',
            '4' => 'BeiDou',
            '5' => 'QZSS',
            '6' => 'NavIC',
            _ => _systemFromTalker(sentenceType),
          }
        : _systemFromTalker(sentenceType);
    _activeBySystem[system] = fields[2] == '1'
        ? <String>{}
        : fields
            .skip(3)
            .take(12)
            .where((field) => field.trim().isNotEmpty)
            .map((field) => field.trim())
            .toSet();
    _satellites = satellites
        .map((satellite) => satellite.copyWith(
              usedInFix: _isUsed(satellite.system, satellite.prn),
            ))
        .toList(growable: false);
    satelliteRevision++;
  }

  void _parseGsv(String sentenceType, List<String> fields) {
    if (fields.length < 4) return;
    final totalMessages = int.tryParse(fields[1]) ?? 0;
    final messageNumber = int.tryParse(fields[2]) ?? 0;
    if (totalMessages <= 0 ||
        messageNumber <= 0 ||
        messageNumber > totalMessages) {
      return;
    }
    final signal = (fields.length - 4) % 4 == 1 ? fields.last : '';
    final cycleKey = '$sentenceType-$signal';
    if (messageNumber == 1) _gsvCycles[cycleKey] = {};
    final cycle = _gsvCycles.putIfAbsent(cycleKey, () => {});
    final readings = <SatelliteReading>[];
    final observedAt = DateTime.now().toUtc();
    for (var index = 4; index + 3 < fields.length; index += 4) {
      final prn = fields[index].trim();
      var system = _systemFromTalker(sentenceType);
      final identifier = int.tryParse(prn) ?? 0;
      if (system == 'GPS' && identifier >= 193 && identifier <= 199) {
        system = 'QZSS';
      }
      if (system == 'GPS' && identifier >= 33 && identifier <= 64) {
        system = 'SBAS';
      }
      final elevation = int.tryParse(fields[index + 1]);
      final azimuth = int.tryParse(fields[index + 2]);
      final snr = int.tryParse(fields[index + 3]);
      if (prn.isEmpty) continue;
      readings.add(SatelliteReading(
        prn: prn,
        system: system,
        elevationDeg: elevation?.clamp(0, 90),
        azimuthDeg: azimuth?.clamp(0, 359),
        snr: (snr ?? 0).clamp(0, 99),
        usedInFix: _isUsed(system, prn),
        observedAtUtc: observedAt,
        source: SatelliteReadingSource.externalNmea,
      ));
    }
    cycle[messageNumber] = readings;
    final merged = <String, SatelliteReading>{};
    for (final messages in _gsvCycles.values) {
      for (final packet in messages.values) {
        for (final reading in packet) {
          if (observedAt.difference(reading.observedAtUtc) >= satelliteMaxAge) {
            continue;
          }
          final key = '${reading.system}-${reading.prn}';
          final previous = merged[key];
          if (previous == null || reading.snr >= previous.snr) {
            merged[key] = reading.copyWith(
              usedInFix: _isUsed(reading.system, reading.prn),
            );
          }
        }
      }
    }
    _satellites = merged.values.toList(growable: false)
      ..sort((a, b) {
        final system = a.system.compareTo(b.system);
        return system != 0 ? system : a.prn.compareTo(b.prn);
      });
    satelliteRevision++;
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

  static String _systemFromTalker(String sentenceType) {
    final talker = sentenceType.length >= 2 ? sentenceType.substring(0, 2) : '';
    return switch (talker) {
      'GP' => 'GPS',
      'GL' => 'GLONASS',
      'GA' => 'Galileo',
      'GB' || 'BD' => 'BeiDou',
      'QZ' || 'GQ' => 'QZSS',
      'GI' => 'NavIC',
      'GN' => 'Mixed',
      _ => 'Other',
    };
  }
}
