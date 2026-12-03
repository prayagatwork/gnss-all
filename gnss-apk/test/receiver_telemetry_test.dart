import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:skytrack_gps_explorer/data/location/android_gnss_platform.dart';
import 'package:skytrack_gps_explorer/data/location/nmea_stream_decoder.dart';
import 'package:skytrack_gps_explorer/domain/models/gps_fix.dart';
import 'package:skytrack_gps_explorer/domain/models/satellite_reading.dart';
import 'package:skytrack_gps_explorer/features/gps_session_controller.dart';

void main() {
  test(
      'fragmented receiver packets independently update position and satellites',
      () {
    final fixes = <GpsFix>[];
    final snapshots = <List<SatelliteReading>>[];
    final decoder =
        NmeaStreamDecoder(onFix: fixes.add, onSatellites: snapshots.add);
    decoder.addBytes(ascii.encode(r'$GPGSV,1,1,01,07,62,138,'));
    expect(snapshots, isEmpty);
    decoder.addBytes(ascii.encode('45\r\n'));
    expect(snapshots.last.single.snr, 45);
    expect(fixes, isEmpty);
    decoder.addBytes(ascii.encode(r'$GLGSV,1,1,01,65,30,210,31' '\n'));
    expect(
        snapshots.last.map((s) => s.system), containsAll(['GPS', 'GLONASS']));
    decoder.addBytes(ascii.encode(r'$GPGSV,1,1,01,07,61,140,20' '\n'));
    expect(snapshots.last.singleWhere((s) => s.system == 'GPS').snr, 20);
    expect(snapshots.last, hasLength(2));
    decoder.addBytes(ascii.encode(
        r'$GPRMC,092751.000,A,5321.6802,N,00630.3372,W,0.06,31.66,280511,,,A*46'
        '\n'));
    expect(fixes, hasLength(1));
    expect(snapshots, hasLength(3));
  });

  for (final bluetooth in [false, true]) {
    testWidgets(
        '${bluetooth ? 'Bluetooth' : 'USB L89'} stream updates live satellites and clears stale data',
        (tester) async {
      final address = bluetooth ? 'AA:BB:CC:DD:EE:FF' : 'usb:7:0';
      SharedPreferences.setMockInitialValues({
        'gnss_source': 'external',
        'external_gnss_connection': bluetooth ? 'bluetooth' : 'usb',
        'external_gnss_address': address
      });
      final calls = <String>[];
      tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(AndroidGnssPlatform.methods, (call) async {
        calls.add(call.method);
        if (call.method == 'usbDevices' || call.method == 'bluetoothDevices') {
          return [
            {'address': address, 'name': 'L89 receiver'}
          ];
        }
        return null;
      });
      final channel = bluetooth
          ? 'com.skytrack.gps/bluetooth_data'
          : 'com.skytrack.gps/usb_data';
      tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(MethodChannel(channel), (_) async => null);
      var now = DateTime.now().toUtc();
      final controller =
          GpsSessionController(canSaveData: () => false, now: () => now);
      await controller.initializeGps();
      expect(calls, contains(bluetooth ? 'connectBluetooth' : 'connectUsb'));
      void send(String nmea) => tester.binding.channelBuffers.push(
          channel,
          const StandardMethodCodec()
              .encodeSuccessEnvelope(Uint8List.fromList(ascii.encode(nmea))),
          (_) {});
      send(r'$GPGSV,1,1,01,07,62,138,45' '\r\n');
      await tester.pump();
      expect(controller.state.satellites.single.snr, 45);
      send(r'$GPGSV,1,1,01,07,60,140,25' '\r\n');
      await tester.pump();
      expect(controller.state.satellites.single.snr, 25);
      now = now.add(const Duration(seconds: 11));
      await tester.pump(const Duration(seconds: 11));
      expect(controller.state.satellites, isEmpty);
      controller.dispose();
      await tester.pump();
      tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(AndroidGnssPlatform.methods, null);
      tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(MethodChannel(channel), null);
    });
  }
}
