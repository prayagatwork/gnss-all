import 'package:flutter_test/flutter_test.dart';
import 'package:skytrack_gps_explorer/data/logging/live_txt_logger.dart';
import 'package:skytrack_gps_explorer/domain/models/gps_fix.dart';
import 'package:skytrack_gps_explorer/features/gps_session_controller.dart';

void main() {
  test('recording duration advances live and stops while paused', () async {
    final controller = GpsSessionController();
    addTearDown(controller.dispose);

    await controller.startRecording(RecordMode.time, 1, false, 10);
    await Future<void>.delayed(const Duration(milliseconds: 1150));

    expect(controller.state.totalDuration.inSeconds, greaterThanOrEqualTo(1));

    controller.togglePause();
    final pausedDuration = controller.state.totalDuration;
    await Future<void>.delayed(const Duration(milliseconds: 1100));

    expect(
      controller.state.totalDuration - pausedDuration,
      lessThan(const Duration(milliseconds: 100)),
    );

    await controller.clearLog();
  });

  test('recorded waypoint timestamps use app recording time', () async {
    final controller = GpsSessionController();
    addTearDown(controller.dispose);
    await controller.setLogStorage(GpsLogStorage.temporary);

    final staleFixTime = DateTime.now().toUtc().subtract(
          const Duration(minutes: 5),
        );
    controller.debugSetCurrentFixForTesting(
      GpsFix(
        receivedAtUtc: staleFixTime,
        latitudeDeg: 19.0728,
        longitudeDeg: 72.8826,
        altitudeM: 7.68,
        speedKmh: 0,
        headingDeg: 244.6,
        accuracyM: 25000,
        sourceMode: 'device+internet',
      ),
    );

    final startedAt = DateTime.now().toUtc();
    await controller.startRecording(RecordMode.time, 1, false, 10);
    await controller.stopRecording();

    expect(controller.state.pathPoints, hasLength(1));
    final recordedAt = controller.state.pathPoints.single.timestamp;
    expect(recordedAt.isAfter(staleFixTime.add(const Duration(minutes: 4))),
        isTrue);
    expect(
      recordedAt.difference(startedAt).abs(),
      lessThan(const Duration(seconds: 2)),
    );

    await controller.clearLog();
  });
}
