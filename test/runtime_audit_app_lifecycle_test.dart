import 'package:flutter_test/flutter_test.dart';

import 'helpers/dart_library_source.dart';

String _library(String path) => readDartLibrarySource(path);

String _method(String source, String declarationPrefix) =>
    extractDartMethodSource(source, declarationPrefix);

void main() {
  test(
    'manual store refresh reloads data in place and resets the busy state',
    () {
      final source = _library('lib/app_split_02.dart');
      final refresh = _method(source, 'Future<void> _refreshData()');

      expect(source, contains('onPressed: _refreshingData ? null : _refreshData'));
      expect(refresh, contains('if (_refreshingData) return'));
      expect(refresh, contains('setState(() => _refreshingData = true)'));
      expect(refresh, contains('reloadAllAfterDatabaseChange()'));
      expect(refresh, contains('catch (error)'));
      expect(refresh, contains('finally'));
      expect(refresh, contains('setState(() => _refreshingData = false)'));
    },
  );

  test(
    'host connection indicator refreshes immediately and every ten seconds',
    () {
      final source = _library('lib/app_split_03.dart');
      final init = _method(source, 'void initState()');
      final dependencies = _method(source, 'void didChangeDependencies()');
      final dispose = _method(source, 'void dispose()');
      final refresh = _method(source, 'Future<void> _refresh()');

      expect(init, contains('Timer.periodic(const Duration(seconds: 10)'));
      expect(init, contains('(_) => _refresh()'));
      expect(dependencies, contains('if (_didStartRefreshLoop) return'));
      expect(dependencies, contains('_didStartRefreshLoop = true'));
      expect(dependencies, contains('_refresh()'));
      expect(dispose, contains('_timer?.cancel()'));
      expect(refresh, contains('_readLanStatus()'));
      expect(refresh, contains('_readDirectStatus()'));
      expect(refresh, contains('_readSyncHealthStatus()'));
      expect(refresh, contains('if (!mounted) return'));
      expect(refresh, contains('_snapshot = _ConnectionStatusSnapshot('));
    },
  );

  test(
    'graceful window close cancels rejected requests and drains writers first',
    () {
      final source = _library('lib/app_split_01.dart');
      final request = _method(
        source,
        'Future<void> _handleWindowLifecycleCall(MethodCall call)',
      );
      final close = _method(
        source,
        'Future<void> _gracefulShutdownAndCloseWindow()',
      );
      final drain = _method(source, 'Future<void> _drainAndCloseStorage()');

      expect(request, contains("call.method == 'requestClose'"));
      expect(request, contains('if (guard != null && !await guard())'));
      expect(request, contains("invokeMethod<void>('cancelClose')"));
      expect(close, contains('if (_shutdownInProgress) return'));
      expect(close, contains('_drainAndCloseStorage().timeout('));
      expect(close, contains('TimeoutException'));
      expect(close, contains("invokeMethod<void>('allowClose')"));
      expect(drain, contains('await _autoSyncController.stop()'));
      expect(drain, contains('_autoDirectSyncController.stop()'));
      expect(drain, contains('UnifiedSyncFactory.disposeDirect(_store)'));
      expect(drain, contains('_store.runtime.prepareForShutdown()'));
      expect(drain, contains('SqliteMigrationManager.shutdown()'));
      expect(
        drain.indexOf('await _autoSyncController.stop()'),
        lessThan(drain.indexOf('_store.runtime.prepareForShutdown()')),
      );
      expect(
        drain.indexOf('_store.runtime.prepareForShutdown()'),
        lessThan(drain.indexOf('SqliteMigrationManager.shutdown()')),
      );
    },
  );

  test(
    'incomplete Direct bootstrap invalidates a remembered local login',
    () {
      final source = _library('lib/data/app_store_startup_migrations.dart');
      final startup = _method(
        source,
        'Future<void> initialize({bool hydrateHeavyData = true})',
      );

      expect(startup, contains('final directBootstrapIncomplete ='));
      expect(startup, contains('initializedIdentity.isClient'));
      expect(
        startup,
        contains("activeSyncTransportNormalized == 'direct'"),
      );
      expect(startup, contains('directSettings.hasBootstrapConfiguration'));
      expect(startup, contains('!directSettings.setupComplete'));
      expect(
        startup,
        contains('if (directBootstrapIncomplete && _activeUser != null)'),
      );
      expect(startup, contains('_activeUser = null'));
      expect(startup, contains('_rememberLogin = false'));
      expect(
        startup,
        contains("AppStore._activeUserKey, ''"),
      );
      expect(
        startup,
        contains("AppStore._rememberLoginKey,"),
      );
      expect(startup, contains("'false',"));
    },
  );

  test(
    'inventory account reconciliation waits for authoritative healthy SQLite startup',
    () {
      final source = _library('lib/data/app_store_startup_migrations.dart');
      final startup = _method(
        source,
        'Future<void> initialize({bool hydrateHeavyData = true})',
      );

      expect(startup, contains('LocalDatabaseService.isSqliteAuthoritative'));
      expect(startup, contains('AccountingService.isAvailable'));
      expect(startup, contains('!unifiedBatchPhase4Blocked'));
      expect(startup, contains('ensureInventoryAccountClassificationMigration()'));
      expect(startup, contains('reconcileInventoryAccountClassification('));
      expect(startup, contains("referenceContext: 'startup'"));
      expect(startup, contains('if (!reconciled)'));
      expect(startup, contains('catch (error, stackTrace)'));
    },
  );

  test(
    'backup import publishes pending work only for a configured Direct host',
    () {
      final source = _library(
        'lib/features/settings/settings_page_backup_helpers.dart',
      );
      final publish = _method(
        source,
        'Future<void> _publishImportedSnapshotToDirectIfNeeded(',
      );

      expect(publish, contains('identity.isHost'));
      expect(publish, contains('identity.isDirectEnabled'));
      expect(publish, contains('direct.isConfigured'));
      expect(publish, contains('direct.copyWith(enabled: true'));
      expect(publish, contains('clearLastPullCursor: true'));
      expect(publish, contains('pushPendingForUnifiedEngine(settings)'));
      expect(publish, contains('catch (error)'));
      expect(publish, contains('backupImport:publishHostSnapshotFailed'));
    },
  );

  test(
    'outbox recovery repairs missing and stale queue rows for remote peers',
    () {
      final source = _library(
        'lib/data/app_store_persistence_sync_core_outbox.dart',
      );
      final reconcile = _method(
        source,
        'Future<void> _reconcileUnsyncedChangesWithQueue()',
      );

      expect(reconcile, contains('final isRemoteClient ='));
      expect(reconcile, contains('final isDirectHost ='));
      expect(reconcile, contains('if (!isRemoteClient && !isDirectHost) return'));
      expect(reconcile, contains("const target = 'host'"));
      expect(
        reconcile,
        contains('if (isRemoteClient && change.deviceId != _deviceId) continue'),
      );
      expect(reconcile, contains('if (existing == null)'));
      expect(reconcile, contains("status: 'pending'"));
      expect(reconcile, contains('attempts: 0'));
      expect(reconcile, contains("existing.status == 'synced'"));
      expect(reconcile, contains('clearNextRetryAt: true'));
      expect(reconcile, contains('if (repaired == 0 && reset == 0) return'));
      expect(reconcile, contains('await _saveSyncStateOnly()'));
    },
  );
}
