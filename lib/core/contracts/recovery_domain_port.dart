import '../../models/backup_models.dart';
import '../../models/app_identity.dart';

abstract class RecoveryDomainPort {
  bool get hasLocalStoreData;
  BackupSummary get currentBackupSummary;
  BackupImportPlan inspectBackupJson(String rawJson);
  BackupValidationResult validateBackupJson(String rawJson);
  bool isEncryptedBackupJson(String rawJson);
  String extractBackupJsonFromLocalBackupArchiveBytes(List<int> bytes);
  String decryptBackupJson(String encryptedBackup, String password);
  Future<String> exportEncryptedBackupJson(String password);
  Future<String> exportBackupJson();
  Future<void> mergeBackupJson(
    String rawJson, {
    bool markSynced = false,
    Set<String>? selectedSectionIds,
  });
  Future<void> importBackupJson(
    String rawJson, {
    Set<String>? selectedSectionIds,
    String? restoreIntentId,
  });
  Future<void> restoreClaimedHostSnapshot(
    Map<String, dynamic> envelope, {
    required AppIdentity identity,
    required Map<String, String> transactionScalars,
    required Set<String> transactionDeletes,
  });
  String exportRecoveryFileJson({String controlPlaneApiUrl = ''});
  Future<Map<String, dynamic>> exportUnifiedSnapshotEnvelope({
    String kind = 'full_store',
    int maxItemsPerChunk = 250,
    int maxEncodedPayloadBytes = 900 * 1024,
  });
  Map<String, String> parseRecoveryFileJson(String rawJson);
  Future<void> factoryResetLocalDevice({
    bool enforcePermission = true,
    bool preserveAdminUsers = false,
    String? operationId,
    Future<void> Function()? persistCompletion,
  });
  Future<void> resetBusinessData({bool keepStoreProfile = true});
}
