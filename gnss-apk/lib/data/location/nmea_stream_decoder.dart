import 'dart:convert';

import '../../domain/models/gps_fix.dart';
import '../../domain/models/satellite_reading.dart';
import 'nmea_parser.dart';

/// Frames fragmented receiver packets; positions and telemetry have independent updates.
class NmeaStreamDecoder {
  final void Function(GpsFix) onFix;
  final void Function(List<SatelliteReading>) onSatellites;
  final NmeaParser parser;
  String _buffer = '';

  NmeaStreamDecoder(
      {required this.onFix, required this.onSatellites, NmeaParser? parser})
      : parser = parser ?? NmeaParser();

  void addBytes(List<int> bytes) {
    _buffer += ascii.decode(bytes, allowInvalid: true);
    while (true) {
      final end = _buffer.indexOf(RegExp(r'[\r\n]'));
      if (end < 0) {
        if (_buffer.length > 8192) _buffer = '';
        return;
      }
      final line = _buffer.substring(0, end);
      _buffer = _buffer.substring(end + 1);
      final revision = parser.satelliteRevision;
      final fix = parser.addSentence(line);
      if (parser.satelliteRevision != revision) onSatellites(parser.satellites);
      if (fix != null) onFix(fix);
    }
  }
}
