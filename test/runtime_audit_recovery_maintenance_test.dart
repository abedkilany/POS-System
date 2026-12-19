import 'package:flutter_test/flutter_test.dart';

import 'helpers/dart_library_source.dart';

String _library(String path) => readDartLibrarySource(path);

String _method(String source, String declarationPrefix) =>
    extractDartMethodSource(source, declarationPrefix);

void main() {
  test(
    'backup merge resolves updated records while selected-section import stays explicit',
    () {
      final merge = _method(
        _library('lib/data/app_store_backup_recovery_merge.dart'),
        'Future<void> mergeBackupJson(',
      );
      final import = _method(
        _library('lib/features/settings/settings_page_backup.dart'),
        'static Future<void> importBackupFile(',
      );

      expect(merge, contains('jsonDecode(rawJson)'));
      expect(
        merge,
        contains('_mergeByUpdatedAt<Product>(_products, products, (item) => item.id);'),
      );
      expect(
        merge,
        contains('_mergeByUpdatedAt<Sale>(_sales, sales, (item) => item.id);'),
      );
      expect(merge, contains('_mergeUsersWithoutUsernameDuplicates(users);'));
      expect(merge, contains('_mergeSyncChanges('));
      expect(
        merge,
        contains('_appIdentity = appIdentity.copyWith('),
      );
      expect(merge, contains('deviceId: _deviceId'));
      expect(import, contains('confirmBackupImport(context, plan)'));
      expect(import, contains('selectedSectionIds: selectedSections'));
    },
  );

  test(
    'recovery identity download requires acknowledgement and exports the signed recovery file',
    () {
      final download = _method(
        _library('lib/features/settings/settings_page_backup.dart'),
        'static Future<void> downloadRecoveryFile(',
      );

      expect(download, contains('barrierDismissible: false'));
      expect(download, contains('value: confirmed'));
      expect(
        download,
        contains('confirmed ? () => Navigator.pop(dialogContext, true) : null'),
      );
      expect(download, contains('identity.storeId'));
      expect(download, contains('identity.branchId'));
      expect(download, contains('identity.recoveryKey'));
      expect(download, contains('exportRecoveryFileJson('));
      expect(download, contains('controlPlaneApiUrl: direct.apiBaseUrl'));
      expect(download, contains('downloadTextFile('));
    },
  );

  test(
    'Direct business recovery is permission-gated and remains distinct from identity recovery',
    () {
      final source =
          _library('lib/features/settings/settings_page_backup.dart');
      final route =
          _method(source, 'static Future<void> recoverExistingStore(');
      final dataRecovery =
          _method(source, 'static Future<void> recoverStoreData(');
      final identityRecovery =
          _method(source, 'static Future<void> recoverStoreIdentity(');

      expect(route, contains('hostDeviceId.trim().isNotEmpty'));
      expect(route, contains('AppPermission.syncManage'));
      expect(route, contains('await recoverStoreData(context, store)'));
      expect(route, contains('await recoverStoreIdentity(context, store)'));
      expect(dataRecovery, contains('storeId.startsWith(\'ST-\')'));
      expect(dataRecovery, contains('AppPermission.syncManage'));
      expect(dataRecovery, contains('barrierDismissible: false'));
      expect(dataRecovery, contains('recoverExistingStoreFromDirect('));
      expect(dataRecovery, contains('recoveryClient.close()'));
      expect(identityRecovery, contains('recoverExistingStoreIdentityFromDirect('));
    },
  );

  test(
    'client rebuild waits for confirmation and routes by active sync mode',
    () {
      final rebuild = _method(
        _library('lib/features/settings/settings_page_backup.dart'),
        'static Future<void> rebuildFromHost(',
      );

      expect(rebuild, contains('barrierDismissible: false'));
      expect(rebuild, contains('if (confirmed != true) return;'));
      expect(
        rebuild,
        contains('identity.syncMode == SyncMode.directConnected'),
      );
      expect(
        rebuild,
        contains('identity.syncMode == SyncMode.marketplaceEnabled'),
      );
      expect(rebuild, contains('UnifiedSyncFactory.directEngine('));
      expect(rebuild, contains('UnifiedSyncFactory.lanEngine('));
      expect(rebuild, contains('.rebuildFromHostSnapshot('));
      expect(rebuild, contains('UnifiedSnapshotProgressView('));
      expect(rebuild, contains('progress.dispose()'));
      expect(
        rebuild.indexOf('if (confirmed != true) return;'),
        lessThan(rebuild.indexOf('.rebuildFromHostSnapshot(')),
      );
    },
  );

  test(
    'host business reset requires backup protection credentials and a final typed confirmation',
    () {
      final reset = _method(
        _library('lib/features/settings/settings_page_data_actions.dart'),
        'Future<void> _resetBusinessData(',
      );

      expect(reset, contains('hostSafety'));
      expect(reset, contains("value: 'other_host_ready'"));
      expect(reset, contains("value: 'not_ready'"));
      expect(reset, contains("value: 'no_connected_devices'"));
      expect(reset, contains('exportEncryptedBackupJson(backupPassword)'));
      expect(reset, contains('RESET_PROTECTION_TOKEN:$token'));
      expect(reset, contains('tokenController.text.trim() == token'));
      expect(reset, contains('confirmController.text.trim() == confirmationWord'));
      expect(reset, contains('verifyAdminPassword(passwordController.text)'));
      expect(reset, contains('SensitiveAction.databaseDestructive'));
      expect(reset, contains('finalController'));
      expect(reset, contains('finalConfirm != true'));
      expect(reset, contains('factoryResetLocalDevice()'));
      expect(
        reset.indexOf('finalConfirm != true'),
        lessThan(reset.indexOf('factoryResetLocalDevice()')),
      );
    },
  );

  test(
    'local device clear requires CONFIRM and sensitive-action authorization before reset',
    () {
      final clear = _method(
        _library('lib/features/settings/settings_page_backup.dart'),
        'static Future<void> clearLocalData(',
      );

      expect(clear, contains("const confirmationWord = 'CONFIRM'"));
      expect(clear, contains('value.trim() == confirmationWord'));
      expect(clear, contains('canDelete ? () => Navigator.pop(dialogContext, true) : null'));
      expect(clear, contains('if (confirmed != true) return;'));
      expect(clear, contains('SensitiveAction.databaseDestructive'));
      expect(clear, contains('factoryResetLocalDevice()'));
      expect(
        clear.indexOf('if (confirmed != true) return;'),
        lessThan(clear.indexOf('factoryResetLocalDevice()')),
      );
    },
  );

  test(
    'recovery checkpoint creation enforces maintenance access and reports refreshed verification',
    () {
      final create = _method(
        _library('lib/features/maintenance/maintenance_page_split_02.dart'),
        'Future<void> _createRecoveryCheckpoint()',
      );

      expect(create, contains('_recoveryRunning'));
      expect(create, contains('widget.store.security.canManageMaintenance'));
      expect(create, contains('createVerifiedCheckpoint()'));
      expect(create, contains('await _refresh(deep: false)'));
      expect(create, contains('result.ok'));
      expect(create, contains('recovery_checkpoint_verified'));
      expect(create, contains('recovery_checkpoint_failed'));
      expect(create, contains('finally'));
      expect(create, contains('_recoveryRunning = false'));
    },
  );

  test(
    'latest-backup verification displays the result and backup path under maintenance access',
    () {
      final verify = _method(
        _library('lib/features/maintenance/maintenance_page_split_02.dart'),
        'Future<void> _verifyLatestRecoveryBackup()',
      );

      expect(verify, contains('widget.store.security.canManageMaintenance'));
      expect(verify, contains('verifyLatestBackup()'));
      expect(verify, contains('await _refresh(deep: false)'));
      expect(verify, contains('SelectableText('));
      expect(verify, contains('result.message'));
      expect(verify, contains('result.path'));
      expect(verify, contains('recovery_restore_drill_passed'));
      expect(verify, contains('recovery_restore_drill_failed'));
      expect(verify, contains('_recoveryRunning = false'));
    },
  );

  test(
    'recovery readiness presents each service check and its ready state under maintenance access',
    () {
      final readiness = _method(
        _library('lib/features/maintenance/maintenance_page_split_02.dart'),
        'Future<void> _showRecoveryReadiness()',
      );

      expect(readiness, contains('widget.store.security.canManageMaintenance'));
      expect(readiness, contains('assessReadiness()'));
      expect(readiness, contains('readiness.ready'));
      expect(readiness, contains('readiness.checks.entries'));
      expect(readiness, contains('for (final entry in entries)'));
      expect(readiness, contains('_recoveryCheckLabel(tr, entry.key)'));
      expect(readiness, contains('disaster_recovery_ready'));
      expect(readiness, contains('disaster_recovery_not_ready'));
      expect(readiness, contains('_recoveryRunning = false'));
    },
  );
}
