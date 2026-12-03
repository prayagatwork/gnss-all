import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import '../../domain/models/gps_fix.dart';
import '../../domain/models/satellite_reading.dart';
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
  final StreamController<GpsFix> _controller =
      StreamController<GpsFix>.broadcast();
  final StreamController<List<SatelliteReading>> _satelliteController =
      StreamController<List<SatelliteReading>>.broadcast();
  final NmeaParser _parser = NmeaParser();
  JSObject? _port;
  JSObject? _reader;
  bool _closed = false;
  String _buffer = '';

  ExternalGnssReceiver._();

  static List<ExternalSerialPortInfo> availablePorts() => const [
        ExternalSerialPortInfo(
          name: 'browser',
          description: 'Choose with Chrome serial picker',
          transportLabel: 'Web Serial',
        ),
      ];

  static Future<List<ExternalSerialPortInfo>>
      pairedBluetoothReceivers() async => availablePorts();

  static Future<List<ExternalSerialPortInfo>> usbReceivers() async =>
      availablePorts();

  static Future<ExternalGnssReceiver> connect(
          {required String portName,
          required int baudRate,
          bool bluetooth = false}) async =>
      open(portName: portName, baudRate: baudRate);

  static ExternalGnssReceiver open({
    required String portName,
    required int baudRate,
  }) {
    final receiver = ExternalGnssReceiver._();
    unawaited(receiver._open(baudRate));
    return receiver;
  }

  Stream<GpsFix> get fixes => _controller.stream;
  Stream<List<SatelliteReading>> get satellites => _satelliteController.stream;

  Future<void> _open(int baudRate) async {
    try {
      final navigator = globalContext['navigator'] as JSObject?;
      final serial = navigator?['serial'] as JSObject?;
      if (serial == null) {
        throw UnsupportedError(
          'Chrome Web Serial is not available in this browser.',
        );
      }

      final port = await serial
          .callMethod<JSPromise<JSObject>>('requestPort'.toJS)
          .toDart;
      if (_closed) return;
      _port = port;

      final options =
          <String, Object>{'baudRate': baudRate}.jsify() as JSObject;
      await port.callMethod<JSPromise<JSAny?>>('open'.toJS, options).toDart;

      final readable = port['readable'] as JSObject?;
      if (readable == null) {
        throw StateError(
            'Browser serial port opened without a readable stream.');
      }

      _reader = readable.callMethod<JSObject>('getReader'.toJS);
      await _readLoop();
    } catch (error) {
      if (!_closed) _controller.addError(error);
    }
  }

  Future<void> _readLoop() async {
    final reader = _reader;
    if (reader == null) return;

    while (!_closed) {
      final result =
          await reader.callMethod<JSPromise<JSObject>>('read'.toJS).toDart;
      final done = (result['done'] as JSBoolean?)?.toDart ?? false;
      if (done) break;

      final value = result['value'];
      if (value != null) {
        _consumeBytes((value as JSUint8Array).toDart);
      }
    }
  }

  Future<void> close() async {
    _closed = true;
    final reader = _reader;
    if (reader != null) {
      reader.callMethod<JSAny?>('releaseLock'.toJS);
    }
    final port = _port;
    if (port != null) {
      unawaited(port.callMethod<JSPromise<JSAny?>>('close'.toJS).toDart);
    }
    unawaited(_controller.close());
    unawaited(_satelliteController.close());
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
      final satellites = _parser.satellites;
      if (satellites.isNotEmpty) _satelliteController.add(satellites);
      if (fix != null) _controller.add(fix);
    }
  }
}
