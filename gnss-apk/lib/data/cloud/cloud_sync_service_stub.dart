import '../logging/live_txt_logger.dart';
import 'cloud_sync_models.dart';
export 'cloud_sync_models.dart';

class CloudSyncService {
  Future<CloudSyncResult> syncFiles({required GpsLogStorage storage}) async =>
      const CloudSyncResult(
          uploaded: 0,
          message: 'Cloud backup is available in the Android app.');
  Future<List<CloudBackupEntry>> listDemoBackups() async => const [];
  void close() {}
}
