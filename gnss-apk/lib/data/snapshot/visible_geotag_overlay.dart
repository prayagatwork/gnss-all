import '../../domain/models/gps_fix.dart';

class VisibleGeotagOverlay {
  static List<String> lines(GpsFix fix) => [
        'Lat ${fix.latitudeDeg.toStringAsFixed(6)}   '
            'Lon ${fix.longitudeDeg.toStringAsFixed(6)}',
        'Alt MSL ${fix.altitudeM?.toStringAsFixed(2) ?? '--'} m   '
            'Acc ${fix.accuracyM.toStringAsFixed(1)} m   '
            'Bearing ${fix.headingDeg?.toStringAsFixed(1) ?? '--'} deg',
        'Time ${_formatLocal(fix.receivedAtUtc)}',
      ];

  static String _formatLocal(DateTime utc) {
    final local = utc.toLocal();
    String pad(int value) => value.toString().padLeft(2, '0');
    return '${local.year}-${pad(local.month)}-${pad(local.day)} '
        '${pad(local.hour)}:${pad(local.minute)}:${pad(local.second)}';
  }
}
