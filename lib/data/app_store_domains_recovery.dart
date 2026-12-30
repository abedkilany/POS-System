part of 'app_store.dart';

final class _RecoveryDomain implements RecoveryDomainPort {
  _RecoveryDomain(this._store)
      : _recoveryFiles = RecoveryFileService(
          identityProvider: () => _store.runtime.identity,
        );
  final AppStore _store;
  final RecoveryFileService _recoveryFiles;

  @override
  bool get hasLocalStoreData =>
      _AppStoreSplitAccessAuth(_store).hasLocalStoreData;

  @override
  BackupSummary get currentBackupSummary => _store.currentBackupSummary;

  @override
  BackupImportPlan inspectBackupJson(String rawJson) =>
      _store.inspectBackupJson(rawJson);

  @override
  BackupValidationResult validateBackupJson(String rawJson) =>
      _store.validateBackupJson(rawJson);

  @override
  bool isEncryptedBackupJson(String rawJson) =>
      _store.isEncryptedBackupJson(rawJson);

  @override
  String extractBackupJsonFromLocalBackupArchiveBytes(List<int> bytes) =>
      _store.extractBackupJsonFromLocalBackupArchiveBytes(bytes);

  @override
  String decryptBackupJson(String encryptedBackup, String password) =>
      _store.decryptBackupJson(encryptedBackup, password);

  @override
  Future<String> exportEncryptedBackupJson(String password) =>
      _store._exportEncryptedBackupJson(password);

  @override
  Future<String> exportBackupJson() =>
      AppStoreRecoveryService(_store).exportBackupJson();

  @override
  Future<void> mergeBackupJson(
    String rawJson, {
    bool markSynced = false,
    Set<String>? selectedSectionIds,
  }) =>
      _store._mergeBackupJson(rawJson, markSynced: markSynced, selectedSectionIds: selectedSectionIds);
  @override
  Future<void> importBackupJson(
    String rawJson, {
    Set<String>? selectedSectionIds,
    String? restoreIntentId,
  }) =>
      AppStoreRecoveryService(_store).importBackupJson(
        rawJson,
        selectedSectionIds: selectedSectionIds,
        restoreIntentId: restoreIntentId,
      );
  @override
  Future<void> restoreClaimedHostSnapshot(
    Map<String, dynamic> envelope, {
    required AppIdentity identity,
    required Map<String, String> transactionScalars,
    required Set<String> transactionDeletes,
  }) =>
      AppStoreRecoveryService(_store).restoreClaimedHostSnapshot(
        envelope,
        identity: identity,
        transactionScalars: transactionScalars,
        transactionDeletes: transactionDeletes,
      );
  @override
  String exportRecoveryFileJson({String controlPlaneApiUrl = ''}) {
    _store.security.requirePermission(AppPermission.backupExport);
    return _recoveryFiles.exportRecoveryFileJson(
      controlPlaneApiUrl: controlPlaneApiUrl,
    );
  }

  @override
  Future<Map<String, dynamic>> exportUnifiedSnapshotEnvelope({
    String kind = 'full_store',
    int maxItemsPerChunk = 250,
    int maxEncodedPayloadBytes = 900 * 1024,
  }) =>
      _AppStoreBackupRecoverySnapshotCrypto(_store).exportUnifiedSnapshotEnvelope(
        kind: kind,
        maxItemsPerChunk: maxItemsPerChunk,
        maxEncodedPayloadBytes: maxEncodedPayloadBytes,
      );

  @override
  Map<String, String> parseRecoveryFileJson(String rawJson) =>
      _recoveryFiles.parseRecoveryFileJson(rawJson);

  @override
  Future<void> factoryResetLocalDevice({
    bool enforcePermission = true,
    bool preserveAdminUsers = false,
    String? operationId,
    Future<void> Function()? persistCompletion,
  }) =>
      _AppStorePersistenceSyncCoreMaintenance(_store).factoryResetLocalDevice(
        enforcePermission: enforcePermission,
        preserveAdminUsers: preserveAdminUsers,
        operationId: operationId,
        persistCompletion: persistCompletion,
      );

  @override
  Future<void> resetBusinessData({bool keepStoreProfile = true}) =>
      _AppStorePersistenceSyncCoreDirtyWrites(_store)
          .resetBusinessData(keepStoreProfile: keepStoreProfile);
}
