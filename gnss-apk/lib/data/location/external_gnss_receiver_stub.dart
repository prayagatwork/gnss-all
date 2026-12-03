import '../../domain/models/gps_fix.dart';
import '../../domain/models/satellite_reading.dart';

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
  ExternalGnssReceiver._();

  static List<ExternalSerialPortInfo> availablePorts() => const [];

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
    throw UnsupportedError(
      'External serial GNSS is available only on desktop/Android builds.',
    );
  }

  Stream<GpsFix> get fixes => const Stream<GpsFix>.empty();
  Stream<List<SatelliteReading>> get satellites =>
      const Stream<List<SatelliteReading>>.empty();

  Future<void> close() async {}
}
