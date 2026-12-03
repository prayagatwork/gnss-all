import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../domain/models/satellite_reading.dart';

class AndroidGnssPlatform {
  static const methods = MethodChannel('com.skytrack.gps/gnss');
  static const _bluetoothEvents =
      EventChannel('com.skytrack.gps/bluetooth_data');
  static const _satelliteEvents = EventChannel('com.skytrack.gps/satellites');

  static bool get isSupported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static Future<List<Map<String, String>>> pairedReceivers() async {
    final devices = await methods.invokeListMethod<dynamic>('bluetoothDevices');
    return [
      for (final device in devices ?? const [])
        {
          'address': device['address'] as String,
          'name': device['name'] as String
        },
    ];
  }

  static Future<List<Map<String, String>>> usbReceivers() async {
    final devices = await methods.invokeListMethod<dynamic>('usbDevices');
    return [
      for (final device in devices ?? const [])
        {
          'address': device['address'] as String,
          'name': device['name'] as String
        }
    ];
  }

  static Future<void> connectUsb(String address, int baudRate) =>
      methods.invokeMethod<void>(
          'connectUsb', {'address': address, 'baudRate': baudRate});
  static Future<void> disconnectUsb() =>
      methods.invokeMethod<void>('disconnectUsb');
  static Stream<List<int>> get usbBytes =>
      const EventChannel('com.skytrack.gps/usb_data')
          .receiveBroadcastStream()
          .map((event) => List<int>.from(event as List));

  static Future<void> openBluetoothSettings() =>
      methods.invokeMethod<void>('bluetoothSettings');
  static Future<void> connect(String address) =>
      methods.invokeMethod<void>('connectBluetooth', {'address': address});
  static Future<void> disconnect() =>
      methods.invokeMethod<void>('disconnectBluetooth');

  static Stream<List<int>> get bluetoothBytes =>
      _bluetoothEvents.receiveBroadcastStream().map(
            (event) => List<int>.from(event as List),
          );

  static Stream<List<SatelliteReading>> get satellites =>
      _satelliteEvents.receiveBroadcastStream().map(
            (event) => [
              for (final item in event as List)
                SatelliteReading(
                  prn: item['prn'] as String,
                  system: item['system'] as String,
                  elevationDeg: (item['elevation'] as num).round(),
                  azimuthDeg: (item['azimuth'] as num).round(),
                  snr: (item['snr'] as num).round(),
                  usedInFix: item['usedInFix'] as bool,
                  observedAtUtc: DateTime.fromMillisecondsSinceEpoch(
                      item['observedAt'] as int,
                      isUtc: true),
                  source: SatelliteReadingSource.deviceGnss,
                ),
            ],
          );
}
