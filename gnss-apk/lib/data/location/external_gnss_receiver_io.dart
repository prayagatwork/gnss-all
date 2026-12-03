import 'dart:async';

import 'package:libserialport/libserialport.dart';

import '../../domain/models/gps_fix.dart';
import '../../domain/models/satellite_reading.dart';
import 'android_gnss_platform.dart';
import 'nmea_stream_decoder.dart';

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
  final SerialPort? _port;
  final SerialPortReader? _reader;
  final bool _bluetooth;
  final bool _usb;
  final StreamController<GpsFix> _controller =
      StreamController<GpsFix>.broadcast();
  final StreamController<List<SatelliteReading>> _satelliteController =
      StreamController<List<SatelliteReading>>.broadcast();
  late final NmeaStreamDecoder _decoder = NmeaStreamDecoder(
    onFix: _controller.add,
    onSatellites: _satelliteController.add,
  );
  StreamSubscription<List<int>>? _subscription;

  ExternalGnssReceiver._(this._port, this._reader)
      : _bluetooth = false,
        _usb = false {
    _subscription = _reader!.stream.listen(
      _decoder.addBytes,
      onError: _controller.addError,
      onDone: _controller.close,
    );
  }

  ExternalGnssReceiver._android({required bool bluetooth})
      : _port = null,
        _reader = null,
        _bluetooth = bluetooth,
        _usb = !bluetooth {
    _subscription = (bluetooth
            ? AndroidGnssPlatform.bluetoothBytes
            : AndroidGnssPlatform.usbBytes)
        .listen(
      _decoder.addBytes,
      onError: _controller.addError,
      onDone: _controller.close,
    );
  }

  static Future<List<ExternalSerialPortInfo>> pairedBluetoothReceivers() async {
    if (!AndroidGnssPlatform.isSupported) {
      return availablePorts()
          .where((port) => port.transportLabel == 'Bluetooth')
          .toList();
    }
    return [
      for (final device in await AndroidGnssPlatform.pairedReceivers())
        ExternalSerialPortInfo(
            name: device['address']!,
            description: device['name'],
            transportLabel: 'Bluetooth SPP'),
    ];
  }

  static Future<List<ExternalSerialPortInfo>> usbReceivers() async {
    if (!AndroidGnssPlatform.isSupported) return availablePorts();
    return [
      for (final device in await AndroidGnssPlatform.usbReceivers())
        ExternalSerialPortInfo(
            name: device['address']!,
            description: device['name'],
            transportLabel: 'USB OTG'),
    ];
  }

  static Future<ExternalGnssReceiver> connect(
      {required String portName,
      required int baudRate,
      bool bluetooth = false}) async {
    if (!AndroidGnssPlatform.isSupported) {
      return open(portName: portName, baudRate: baudRate);
    }
    final receiver = ExternalGnssReceiver._android(bluetooth: bluetooth);
    try {
      if (bluetooth) {
        await AndroidGnssPlatform.connect(portName);
      } else {
        await AndroidGnssPlatform.connectUsb(portName, baudRate);
      }
      return receiver;
    } catch (_) {
      await receiver.close();
      rethrow;
    }
  }

  static List<ExternalSerialPortInfo> availablePorts() {
    if (AndroidGnssPlatform.isSupported) return const [];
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
  Stream<List<SatelliteReading>> get satellites => _satelliteController.stream;

  Future<void> close() async {
    await _subscription?.cancel();
    _subscription = null;
    _reader?.close();
    _port?.close();
    _port?.dispose();
    if (_bluetooth) await AndroidGnssPlatform.disconnect();
    if (_usb) await AndroidGnssPlatform.disconnectUsb();
    await _controller.close();
    await _satelliteController.close();
  }

  static String _transportLabel(int transport) {
    return switch (transport) {
      SerialPortTransport.usb => 'USB',
      SerialPortTransport.bluetooth => 'Bluetooth',
      _ => 'Serial',
    };
  }
}
