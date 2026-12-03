import '../../domain/models/path_point.dart';

enum LiveLogFormat { txt, csv }

enum GpsLogStorage { appDocuments, temporary }

class LiveTxtLogger {
  static Future<String?> start({
    LiveLogFormat format = LiveLogFormat.txt,
    GpsLogStorage storage = GpsLogStorage.appDocuments,
  }) async =>
      null;
  static Future<void> append(
    String path,
    PathPoint point, {
    LiveLogFormat format = LiveLogFormat.txt,
  }) async {}
  static Future<void> delete(String path) async {}
}
