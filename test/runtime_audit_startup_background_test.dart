import 'package:flutter_test/flutter_test.dart';

import 'helpers/dart_library_source.dart';

String _library(String path) => readDartLibrarySource(path);

String _method(String source, String declarationPrefix) =>
    extractDartMethodSource(source, declarationPrefix);

void main() {
  test(
    'startup initializes the store and restores theme and locale before starting sync',
    () {
      final source = _library('lib/app_split_01.dart');
      final initialize = _method(source, 'Future<void> _initializeApp()');

      expect(initialize, contains('_store.runtime.initialize(hydrateHeavyData: false)'));
      expect(initialize, contains('_store.runtime.loadThemeMode()'));
      expect(initialize, contains('_store.runtime.loadLocale()'));
      expect(initialize, contains("_startupError = ''"));
      expect(initialize, contains('if (_store.security.activeUser != null)'));
      expect(initialize, contains('unawaited(_startSyncAfterLogin())'));
      expect(initialize, contains('catch (error)'));
      expect(initialize, contains('_startupError = error.toString()'));
    },
  );

  test(
    'login startup recovers accounting sync state before starting both automatic transports',
    () {
      final source = _library('lib/app_split_01.dart');
      final start = _method(source, 'Future<void> _startSyncAfterLogin()');

      expect(start, contains('if (_syncStarted || _store.security.activeUser == null) return'));
      expect(start, contains('_syncStarted = true'));
      expect(start, contains("'ventio_app.start_sync_after_login'"));
      expect(start, contains('_store.sync.recoverPhase8AccountingSyncAfterStartup()'));
      expect(start.indexOf('recoverPhase8AccountingSyncAfterStartup'), lessThan(start.indexOf('_autoSyncController.start()')));
      expect(start, contains('unawaited(_autoSyncController.start())'));
      expect(start, contains('unawaited(_autoDirectSyncController.start())'));
      expect(start, contains('unawaited(_startBackupsAfterLogin())'));
      expect(start, contains('activeUser == null) return'));
    },
  );

  test(
    'local automatic backup waits for an active login and keeps its failure independent',
    () {
      final source = _library('lib/app_split_01.dart');
      final backups = _method(source, 'Future<void> _startBackupsAfterLogin()');

      expect(backups, contains('Future<void>.delayed(const Duration(seconds: 15))'));
      expect(backups, contains('if (!mounted || _store.security.activeUser == null) return'));
      expect(backups, contains("'ventio_app.run_local_backup_after_login'"));
      expect(backups, contains('LocalAutoBackupService.runDueBackup(_store)'));
      expect(backups, contains('catch (_)'));
      expect(backups, contains('The backup service records its own error status.'));
      expect(backups, contains('if (!mounted || _store.security.activeUser == null) return'));
      expect(backups.indexOf('LocalAutoBackupService.runDueBackup'), lessThan(backups.indexOf('GoogleDriveBackupService.runDueBackup')));
    },
  );

  test(
    'Drive automatic backup rechecks login after local backup and handles its own failure',
    () {
      final source = _library('lib/app_split_01.dart');
      final backups = _method(source, 'Future<void> _startBackupsAfterLogin()');

      final localIndex = backups.indexOf('LocalAutoBackupService.runDueBackup');
      final driveIndex = backups.indexOf('GoogleDriveBackupService.runDueBackup');
      expect(localIndex, greaterThanOrEqualTo(0));
      expect(driveIndex, greaterThan(localIndex));
      expect(backups.substring(localIndex, driveIndex), contains('catch (_)'));
      expect(backups.substring(localIndex, driveIndex), contains('activeUser == null) return'));
      expect(backups.substring(driveIndex), contains("'ventio_app.run_google_backup_after_login'"));
      expect(backups.substring(driveIndex), contains('catch (_)'));
      expect(backups.substring(driveIndex), contains('The backup service records its own error status.'));
    },
  );

  test(
    'automatic LAN sync requires an active configured client and retries host-target work before syncing',
    () {
      final source = _library(
        'lib/core/sync_unified/unified_auto_sync_controller.dart',
      );
      final sync = _method(source, 'Future<void> _runClientSync()');

      expect(sync, contains('if (_running || _disposed) return'));
      expect(sync, contains('_lanAllowedForCurrentRole(settings)'));
      expect(sync, contains('!settings.autoSyncEnabled'));
      expect(sync, contains('!settings.isClient'));
      expect(sync, contains("settings.host.trim().isEmpty"));
      expect(sync, contains('await store.sync.retryFailed(target: UnifiedSyncQueueTarget.host)'));
      expect(sync, contains('UnifiedSyncFactory.lanEngine(store, settings: settings).syncNow('));
      expect(sync, contains("_snapshotOnlyProgress('LAN')"));
      expect(sync, contains('_running = false'));
    },
  );

  test(
    'automatic Direct sync runs only for the selected Direct transport and never falls back to LAN',
    () {
      final source = _library(
        'lib/core/sync_unified/unified_auto_sync_controller.dart',
      );
      final direct = source.substring(
        source.indexOf('class UnifiedAutoDirectSyncController'),
      );
      final tick = _method(direct, 'Future<void> _tick()');

      expect(tick, contains("activeSyncTransportNormalized != 'direct'"));
      expect(tick, contains('if (_running)'));
      expect(tick, contains('UnifiedSyncFactory.directEngine(store).syncNow()'));
      expect(tick, contains('Direct failures remain Direct failures'));
      expect(tick, contains('Never fall back'));
      expect(tick, contains("SyncDiagnosticsLog.add('[DIRECT] sync failed=$error')"));
      expect(tick, contains('_running = false'));
    },
  );

  test(
    'stale sync work is recovered before failed work is retried for each queue target',
    () {
      final source = _library(
        'lib/core/sync_unified/unified_auto_sync_controller.dart',
      );
      final recover = _method(
        source,
        'Future<void> _recoverSyncQueues(',
      );
      final client = _method(
        source,
        'Future<void> _recoverClientSyncQueue(SyncSession store)',
      );

      expect(recover, contains('for (final target in targets)'));
      expect(recover, contains('await store.sync.recoverStale(target: target)'));
      expect(recover, contains('await store.sync.retryFailed(target: target)'));
      expect(
        recover.indexOf('recoverStale'),
        lessThan(recover.indexOf('retryFailed')),
      );
      expect(client, contains("_recoverSyncQueues(store, const ['host'])"));
    },
  );
}
