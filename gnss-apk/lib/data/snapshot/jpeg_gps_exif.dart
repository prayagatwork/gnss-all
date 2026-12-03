import 'dart:convert';
import 'dart:typed_data';

import '../../domain/models/gps_fix.dart';

class JpegGpsExif {
  static Uint8List geotag(Uint8List jpegBytes, GpsFix fix) {
    if (!_isJpeg(jpegBytes)) return jpegBytes;

    final exifSegment = _buildExifSegment(fix);
    final output = BytesBuilder(copy: false)
      ..add(jpegBytes.sublist(0, 2))
      ..add(exifSegment);

    var index = 2;
    while (index + 4 <= jpegBytes.length && jpegBytes[index] == 0xFF) {
      final marker = jpegBytes[index + 1];
      if (marker == 0xDA || marker == 0xD9) break;

      final length = _readUint16(jpegBytes, index + 2);
      final segmentEnd = index + 2 + length;
      if (length < 2 || segmentEnd > jpegBytes.length) break;

      final isExifApp1 = marker == 0xE1 &&
          length >= 8 &&
          index + 10 <= jpegBytes.length &&
          jpegBytes[index + 4] == 0x45 &&
          jpegBytes[index + 5] == 0x78 &&
          jpegBytes[index + 6] == 0x69 &&
          jpegBytes[index + 7] == 0x66 &&
          jpegBytes[index + 8] == 0x00 &&
          jpegBytes[index + 9] == 0x00;
      if (!isExifApp1) {
        output.add(jpegBytes.sublist(index, segmentEnd));
      }
      index = segmentEnd;
    }

    output.add(jpegBytes.sublist(index));
    return output.toBytes();
  }

  static bool _isJpeg(Uint8List bytes) =>
      bytes.length > 4 && bytes[0] == 0xFF && bytes[1] == 0xD8;

  static Uint8List _buildExifSegment(GpsFix fix) {
    final tiff = _TiffBuilder();
    const ifd0Offset = 8;
    const ifd0EntryCount = 2;
    const gpsIfdOffset = ifd0Offset + 2 + ifd0EntryCount * 12 + 4;
    final hasDirection = fix.headingDeg != null;
    final hasSpeed = fix.speedKmh != null;
    final gpsEntryCount = 8 + (hasSpeed ? 2 : 0) + (hasDirection ? 2 : 0);
    var dataOffset = gpsIfdOffset + 2 + gpsEntryCount * 12 + 4;

    final latRef = fix.latitudeDeg >= 0 ? 'N' : 'S';
    final lonRef = fix.longitudeDeg >= 0 ? 'E' : 'W';
    final lat = _degreesMinutesSeconds(fix.latitudeDeg.abs());
    final lon = _degreesMinutesSeconds(fix.longitudeDeg.abs());
    final altitude = ((fix.altitudeM ?? 0).abs() * 100).round();
    final altitudeRef = (fix.altitudeM ?? 0) < 0 ? 1 : 0;
    final timestamp = fix.receivedAtUtc.toUtc();
    final dateStamp = _dateStamp(timestamp);

    final latitudeOffset = dataOffset;
    dataOffset += 24;
    final longitudeOffset = dataOffset;
    dataOffset += 24;
    final altitudeOffset = dataOffset;
    dataOffset += 8;
    final timeOffset = dataOffset;
    dataOffset += 24;
    final dateOffset = dataOffset;
    dataOffset += dateStamp.length + 1;
    final speedOffset = dataOffset;
    if (hasSpeed) dataOffset += 8;
    final directionOffset = dataOffset;
    if (hasDirection) dataOffset += 8;
    final description = _description(fix);
    final descriptionOffset = dataOffset;

    tiff
      ..ascii('II')
      ..uint16(42)
      ..uint32(ifd0Offset)
      ..uint16(ifd0EntryCount)
      ..ifdEntry(0x010E, 2, description.length + 1, descriptionOffset)
      ..ifdEntry(0x8825, 4, 1, gpsIfdOffset)
      ..uint32(0)
      ..uint16(gpsEntryCount)
      ..ifdAsciiInline(0x0001, latRef)
      ..ifdEntry(0x0002, 5, 3, latitudeOffset)
      ..ifdAsciiInline(0x0003, lonRef)
      ..ifdEntry(0x0004, 5, 3, longitudeOffset)
      ..ifdByteInline(0x0005, altitudeRef)
      ..ifdEntry(0x0006, 5, 1, altitudeOffset)
      ..ifdEntry(0x0007, 5, 3, timeOffset);

    if (hasSpeed) {
      tiff
        ..ifdAsciiInline(0x000C, 'K')
        ..ifdEntry(0x000D, 5, 1, speedOffset);
    }

    if (hasDirection) {
      tiff
        ..ifdAsciiInline(0x0010, 'T')
        ..ifdEntry(0x0011, 5, 1, directionOffset);
    }

    tiff
      ..ifdEntry(0x001D, 2, dateStamp.length + 1, dateOffset)
      ..uint32(0)
      ..rationals(lat)
      ..rationals(lon)
      ..uint32(altitude)
      ..uint32(100)
      ..uint32(timestamp.hour)
      ..uint32(1)
      ..uint32(timestamp.minute)
      ..uint32(1)
      ..uint32(timestamp.second)
      ..uint32(1)
      ..ascii('$dateStamp\x00');

    if (hasSpeed) {
      tiff
        ..uint32((fix.speedKmh! * 100).round())
        ..uint32(100);
    }

    if (hasDirection) {
      tiff
        ..uint32((fix.headingDeg! * 100).round())
        ..uint32(100);
    }

    tiff.ascii('$description\x00');

    final exifPayload = BytesBuilder(copy: false)
      ..add(ascii.encode('Exif\x00\x00'))
      ..add(tiff.bytes());
    final payload = exifPayload.toBytes();
    final segmentLength = payload.length + 2;

    return Uint8List.fromList([
      0xFF,
      0xE1,
      segmentLength >> 8,
      segmentLength & 0xFF,
      ...payload,
    ]);
  }

  static List<_Rational> _degreesMinutesSeconds(double value) {
    final degrees = value.floor();
    final minutesFloat = (value - degrees) * 60;
    final minutes = minutesFloat.floor();
    final seconds = ((minutesFloat - minutes) * 60 * 10000).round();
    return [
      _Rational(degrees, 1),
      _Rational(minutes, 1),
      _Rational(seconds, 10000),
    ];
  }

  static String _dateStamp(DateTime timestamp) {
    String pad(int value) => value.toString().padLeft(2, '0');
    return '${timestamp.year}:${pad(timestamp.month)}:${pad(timestamp.day)}';
  }

  static String _description(GpsFix fix) {
    final timestamp = fix.receivedAtUtc.toUtc().toIso8601String();
    final altitude =
        fix.altitudeM == null ? '--' : '${fix.altitudeM!.toStringAsFixed(2)} m';
    final bearing = fix.headingDeg == null
        ? '--'
        : '${fix.headingDeg!.toStringAsFixed(1)} deg';
    final speed = fix.speedKmh == null
        ? '--'
        : '${fix.speedKmh!.toStringAsFixed(2)} km/h';
    return 'GNSS geotag: lat ${fix.latitudeDeg.toStringAsFixed(6)}, '
        'lon ${fix.longitudeDeg.toStringAsFixed(6)}, alt $altitude, '
        'bearing $bearing, speed $speed, accuracy '
        '${fix.accuracyM.toStringAsFixed(1)} m, time $timestamp';
  }

  static int _readUint16(Uint8List bytes, int offset) =>
      (bytes[offset] << 8) | bytes[offset + 1];
}

class _Rational {
  final int numerator;
  final int denominator;

  const _Rational(this.numerator, this.denominator);
}

class _TiffBuilder {
  final BytesBuilder _bytes = BytesBuilder(copy: false);

  void ascii(String value) => _bytes.add(asciiCodec.encode(value));

  void uint16(int value) {
    _bytes.add([value & 0xFF, (value >> 8) & 0xFF]);
  }

  void uint32(int value) {
    _bytes.add([
      value & 0xFF,
      (value >> 8) & 0xFF,
      (value >> 16) & 0xFF,
      (value >> 24) & 0xFF,
    ]);
  }

  void ifdEntry(int tag, int type, int count, int valueOrOffset) {
    uint16(tag);
    uint16(type);
    uint32(count);
    uint32(valueOrOffset);
  }

  void ifdAsciiInline(int tag, String value) {
    uint16(tag);
    uint16(2);
    uint32(2);
    final code = value.codeUnitAt(0);
    _bytes.add([code, 0, 0, 0]);
  }

  void ifdByteInline(int tag, int value) {
    uint16(tag);
    uint16(1);
    uint32(1);
    _bytes.add([value, 0, 0, 0]);
  }

  void rationals(List<_Rational> values) {
    for (final value in values) {
      uint32(value.numerator);
      uint32(value.denominator);
    }
  }

  Uint8List bytes() => _bytes.toBytes();
}

const asciiCodec = AsciiCodec();
