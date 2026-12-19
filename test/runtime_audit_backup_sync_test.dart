import 'package:flutter_test/flutter_test.dart';

import 'helpers/dart_library_source.dart';

String _library(String path) => readDartLibrarySource(path);

String _method(String source, String declarationPrefix) =>
    extractDartMethodSource(source, declarationPrefix);

void main() {
  test(
    'automatic sync retries eligible failed work and recovers stale queue entries',
    () {
      final controller =
          _library('lib/core/sync_unified/unified_auto_sync_controller.dart');
      final recover = _method(controller, 'Future<void> _recoverSyncQueues(');
      final lanClient = _method(controller, 'Future<void> _runClientSync()');
      final directClient = _method(controller, 'Future<void> _tick()');

      expect(recover, contains('await store.sync.recoverStale(target: target)'));
      expect(recover, contains('await store.sync.retryFailed(target: target)'));
      expect(lanClient, contains('store.sync.retryFailed('));
      expect(lanClient, contains('UnifiedSyncQueueTarget.host'));
      expect(lanClient, contains('UnifiedSyncFactory.lanEngine(store, settings: settings).syncNow('));
      expect(directClient, contains("activeSyncTransportNormalized != 'direct'"));
      expect(directClient, contains('UnifiedSyncFactory.directEngine(store).syncNow()'));
      expect(directClient, contains('_running = false'));
    },
  );

  test(
    'automatic local-backup settings preserve schedule values and remain unavailable on clients',
    () {
      final source =
          _library('lib/features/settings/settings_page_backup_widgets.dart');
      final local =
          source.substring(source.indexOf('class _AutoLocalBackupSettingsCardState'));
      final draft = _method(local, 'LocalAutoBackupSettings _draftSettings(');
      final save = _method(local, 'Future<void> _save({bool? enabled})');

      expect(draft, contains('locationPath: _pathController.text.trim()'));
      expect(draft, contains('dailyCount:'));
      expect(draft, contains('weeklyCount:'));
      expect(draft, contains('monthlyCount:'));
      expect(draft, contains('LocalAutoBackupService.defaultDailyCount'));
      expect(save, contains('LocalAutoBackupService.saveSettings(next)'));
      expect(save, contains('local_backup_settings_saved'));
      expect(local, contains('value: !disabled && settings.enabled'));
      expect(local, contains('disabled || _saving'));
      expect(local, contains('_save(enabled: value)'));
      expect(local, contains('LocalAutoBackupService.createBackupNow'));
      expect(local, contains('local_backup_host_only'));
    },
  );

  test(
    'manual local backup saves changed settings before creating an encrypted backup',
    () {
      final source =
          _library('lib/features/settings/settings_page_backup_widgets.dart');
      final local =
          source.substring(source.indexOf('class _AutoLocalBackupSettingsCardState'));
      final backupNow = _method(local, 'Future<void> _backupNow()');

      expect(backupNow, contains('if (_hasChanges)'));
      expect(backupNow, contains('await _save()'));
      expect(backupNow, contains('LocalAutoBackupService.loadSettings()'));
      expect(backupNow, contains('LocalAutoBackupService.createBackupNow('));
      expect(backupNow, contains("reason: 'manual'"));
      expect(backupNow, contains('local_backup_completed'));
      expect(backupNow, contains('local_backup_failed'));
    },
  );

  test(
    'Google Drive backup settings save credentials, folder, schedule, and enabled state',
    () {
      final source =
          _library('lib/features/settings/settings_page_backup_widgets.dart');
      final drive = source.substring(
          source.indexOf('class _GoogleDriveBackupSettingsCardState'));
      final draft = _method(drive, 'GoogleDriveBackupSettings _draftSettings(');
      final save = _method(
        drive,
        'Future<GoogleDriveBackupSettings?> _save({bool? enabled})',
      );

      expect(draft, contains('clientId: _clientIdController.text.trim()'));
      expect(draft, contains('clientSecret: _clientSecretController.text.trim()'));
      expect(draft, contains('folderId: _folderIdController.text.trim()'));
      expect(draft, contains('dailyCount:'));
      expect(draft, contains('weeklyCount:'));
      expect(draft, contains('monthlyCount:'));
      expect(save, contains('GoogleDriveBackupService.saveSettings(next)'));
      expect(save, contains('google_drive_backup_settings_saved'));
      expect(drive, contains('value: !disabled && connected && settings.enabled'));
      expect(drive, contains('disabled || _saving || !connected'));
    },
  );

  test(
    'Google Drive connection saves pending settings and reports connection failure',
    () {
      final source =
          _library('lib/features/settings/settings_page_backup_widgets.dart');
      final drive = source.substring(
          source.indexOf('class _GoogleDriveBackupSettingsCardState'));
      final connect = _method(drive, 'Future<void> _startConnect()');

      expect(connect, contains('if (_hasChanges)'));
      expect(connect, contains('await _save()'));
      expect(connect, contains('GoogleDriveBackupService.connectWithServer(settings)'));
      expect(connect, contains('google_drive_connected'));
      expect(connect, contains('google_drive_connection_failed'));
      expect(drive, contains('googleConfigured'));
      expect(drive, contains('_startConnect'));
    },
  );

  test(
    'Google Drive disconnect clears authorization and reloads settings',
    () {
      final source =
          _library('lib/features/settings/settings_page_backup_widgets.dart');
      final drive = source.substring(
          source.indexOf('class _GoogleDriveBackupSettingsCardState'));
      final disconnect = _method(drive, 'Future<void> _disconnect()');

      expect(disconnect, contains('GoogleDriveBackupService.disconnect()'));
      expect(disconnect, contains('await _load()'));
      expect(disconnect, contains('google_drive_disconnected'));
      expect(drive, contains('connected && settings.folderId.trim().isNotEmpty'));
      expect(drive, contains('_disconnect'));
    },
  );

  test(
    'manual Google Drive backup saves pending settings and uploads with a manual reason',
    () {
      final source =
          _library('lib/features/settings/settings_page_backup_widgets.dart');
      final drive = source.substring(
          source.indexOf('class _GoogleDriveBackupSettingsCardState'));
      final backupNow = _method(drive, 'Future<void> _backupNow()');

      expect(backupNow, contains('if (_hasChanges)'));
      expect(backupNow, contains('GoogleDriveBackupService.loadSettings()'));
      expect(backupNow, contains('GoogleDriveBackupService.createBackupNow('));
      expect(backupNow, contains("reason: 'manual'"));
      expect(backupNow, contains('google_drive_backup_completed'));
      expect(backupNow, contains('google_drive_backup_failed'));
      expect(drive, contains('!connected ? null : _backupNow'));
    },
  );

  test(
    'Drive backup download handles empty lists, selection cancellation, and binary output',
    () {
      final source =
          _library('lib/features/settings/settings_page_backup_widgets.dart');
      final drive = source.substring(
          source.indexOf('class _GoogleDriveBackupSettingsCardState'));
      final download = _method(drive, 'Future<void> _downloadFromDrive()');

      expect(download, contains('GoogleDriveBackupService.listBackupFiles('));
      expect(download, contains('if (files.isEmpty)'));
      expect(download, contains('no_google_drive_backups_found'));
      expect(download, contains('if (selected == null) return;'));
      expect(download, contains('GoogleDriveBackupService.downloadBackupFile('));
      expect(download, contains('downloadBinaryFile('));
      expect(download, contains('google_drive_backup_downloaded'));
      expect(download, contains('google_drive_backup_download_failed'));
    },
  );

  test(
    'Google credentials import accepts installed or web clients and rejects missing credentials',
    () {
      final source =
          _library('lib/features/settings/settings_page_backup_widgets.dart');
      final drive = source.substring(
          source.indexOf('class _GoogleDriveBackupSettingsCardState'));
      final import = _method(drive, 'Future<void> _importGoogleCredentialsFile()');

      expect(import, contains("allowedExtensions: const ['json']"));
      expect(import, contains("decoded['installed'] is Map"));
      expect(import, contains("decoded['web'] is Map"));
      expect(import, contains("section['client_id']"));
      expect(import, contains("section['client_secret']"));
      expect(import, contains('clientId.isEmpty'));
      expect(import, contains('await _save()'));
      expect(import, contains('empty_google_credentials_file'));
      expect(import, contains('invalid_google_credentials_file'));
      expect(import, contains('google_client_id_not_found'));
    },
  );

  test(
    'copying the Drive backup folder requires a folder ID and copies its URL',
    () {
      final source =
          _library('lib/features/settings/settings_page_backup_widgets.dart');
      final drive = source.substring(
          source.indexOf('class _GoogleDriveBackupSettingsCardState'));
      final copy = _method(drive, 'Future<void> _copyDriveFolderLink()');

      expect(copy, contains('_settings?.folderId.trim()'));
      expect(copy, contains("if (folderId.isEmpty) return;"));
      expect(copy, contains('https://drive.google.com/drive/folders/'));
      expect(copy, contains('Clipboard.setData(ClipboardData('));
      expect(copy, contains('drive_folder_link_copied'));
    },
  );
}
