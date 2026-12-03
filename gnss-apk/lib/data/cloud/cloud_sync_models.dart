class CloudSyncResult {
  final int uploaded;
  final int deleted;
  final String message;
  final bool isDemo;
  const CloudSyncResult(
      {required this.uploaded,
      this.deleted = 0,
      required this.message,
      this.isDemo = false});
}

class CloudBackupEntry {
  final String name;
  final int sizeBytes;
  final DateTime backedUpAtUtc;
  const CloudBackupEntry(
      {required this.name,
      required this.sizeBytes,
      required this.backedUpAtUtc});
}
