import 'dart:async';
import 'dart:convert';

import 'package:libserialport/libserialport.dart';

import '../../domain/models/gps_fix.dart';
import 'nmea_parser.dart';

class ExternalSerialPortInfo {
  final String name;
  final String? description;
  final String transportLabel;

  const ExternalSerialPortInfo({
    required this.name,
    required this.description,
    required this.transportLabel,
  });

  String get label => description == null || description!.isEmpty
      ? '$name ($transportLabel)'
      : '$name - $description ($transportLabel)';
}

class ExternalGnssReceiver {
  final SerialPort _port;
  final SerialPortReader _reader;
  final StreamController<GpsFix> _controller =
      StreamController<GpsFix>.broadcast();
  final NmeaParser _parser = NmeaParser();
  StreamSubscription<List<int>>? _subscription;
  String _buffer = '';

  ExternalGnssReceiver._(this._port, this._reader) {
    _subscription = _reader.stream.listen(
      _consumeBytes,
      onError: _controller.addError,
      onDone: _controller.close,
    );
  }

  static List<ExternalSerialPortInfo> availablePorts() {
    return SerialPort.availablePorts.map((name) {
      final port = SerialPort(name);
      try {
        return ExternalSerialPortInfo(
          name: name,
          description: port.description,
          transportLabel: _transportLabel(port.transport),
        );
      } finally {
        port.dispose();
      }
    }).toList();
  }

  static ExternalGnssReceiver open({
    required String portName,
    required int baudRate,
  }) {
    final port = SerialPort(portName);
    var opened = false;
    try {
      opened = port.openRead();
      if (!opened) {
        throw StateError(
          SerialPort.lastError?.message ?? 'Could not open $portName',
        );
      }

      final config = SerialPortConfig()
        ..baudRate = baudRate
        ..bits = 8
        ..parity = SerialPortParity.none
        ..stopBits = 1
        ..setFlowControl(SerialPortFlowControl.none);
      port.config = config;
      config.dispose();
      port.flush(SerialPortBuffer.input);

      final reader = SerialPortReader(port, timeout: 250);
      return ExternalGnssReceiver._(port, reader);
    } catch (_) {
      if (opened) port.close();
      port.dispose();
      rethrow;
    }
  }

  Stream<GpsFix> get fixes => _controller.stream;

  void close() {
    unawaited(_subscription?.cancel());
    _reader.close();
    _port.close();
    _port.dispose();
    unawaited(_controller.close());
  }

  void _consumeBytes(List<int> bytes) {
    _buffer += ascii.decode(bytes, allowInvalid: true);
    while (true) {
      final index = _buffer.indexOf('\n');
      if (index < 0) {
        if (_buffer.length > 4096) {
          _buffer = _buffer.substring(_buffer.length - 4096);
        }
        return;
      }

      final line = _buffer.substring(0, index).trimRight();
      _buffer = _buffer.substring(index + 1);
      final fix = _parser.addSentence(line);
      if (fix != null) _controller.add(fix);
    }
  }

  static String _transportLabel(int transport) {
    return switch (transport) {
      SerialPortTransport.usb => 'USB',
      SerialPortTransport.bluetooth => 'Bluetooth',
      _ => 'Serial',
    };
  }
}
