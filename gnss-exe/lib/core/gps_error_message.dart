/// Converts platform location failures into messages that are useful in the UI.
String gpsErrorMessage(Object error) {
  final rawMessage = error.toString();
  final normalized = rawMessage.toLowerCase();

  if (normalized.contains('org.freedesktop.geoclue2') ||
      normalized.contains('org.freedesktop.dbus.error.serviceunknown') ||
      normalized.contains('serviceunknown') ||
      normalized.contains('serviceunkown')) {
    return 'The Linux location service (GeoClue) is unavailable. '
        'Install and start GeoClue, then retry GPS.';
  }

  return 'Could not start device GPS: $rawMessage';
}
