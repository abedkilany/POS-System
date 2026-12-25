import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/sync_unified/sync_device_state.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/app_identity.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Future<void> _reopenValidatedSqlite() async {
  final status =
      await SqliteMigrationManager.initializeFromExistingSqliteIfValidated();
  expect(status.sqliteFoundationReady, isTrue);
  await LocalDatabaseService.useSqliteDatabaseForTesting(
    SqliteMigrationManager.database!,
  );
  await LocalDatabaseService.initialize();
}

Future<String> _readKey(String table, String key) async {
  final row = await SqliteMigrationManager.database!.customSelect(
    'SELECT value FROM $table WHERE key = ?',
    variables: <Variable<Object>>[Variable<String>(key)],
  ).getSingle();
  return row.read<String>('value');
}

Future<void> _expectStoredAndMirrored(String key, String expected) async {
  expect(await _readKey('settings', key), expected);
  expect(await _readKey('local_key_values', key), expected);
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M02-W3-SEC-014-R-01 suspended client projection survives SQLite AppStore restarts',
    () async {
      final store = await support.readyPhase5SqliteStore();
      await store.security.logout();
      final clientIdentity = store.runtime.identity.copyWith(
        deviceRole: DeviceRole.client,
        syncMode: SyncMode.localOnly,
        activeSyncTransport: '',
      );
      await LocalDatabaseService.setString(
        'app_identity_v1',
        jsonEncode(clientIdentity.toJson()),
      );
      await store.runtime.reloadAllAfterDatabaseChange();
      expect(store.runtime.identity.isClient, isTrue);

      const suspensionReason = 'M02-W3 persisted host suspension';
      await store.runtime.markSuspendedByHost(reason: suspensionReason);
      final suspendedAt = ClientSuspensionStateStore.updatedAt;
      expect(suspendedAt, isNotNull);
      expect(store.runtime.isSuspendedByHost, isTrue);
      await _expectStoredAndMirrored('client_suspended_by_host_v1', 'true');
      await _expectStoredAndMirrored(
        'client_suspended_by_host_reason_v1',
        suspensionReason,
      );
      await _expectStoredAndMirrored(
        'client_suspended_by_host_updated_at_v1',
        suspendedAt!.toIso8601String(),
      );

      await support.shutdownPhase5SqliteStoreForTesting();
      await _reopenValidatedSqlite();
      final restarted = AppStore();
      late String clearedAtIso;
      try {
        await restarted.runtime.initialize();
        expect(restarted.runtime.identity.isClient, isTrue);
        expect(restarted.runtime.isSuspendedByHost, isTrue);
        expect(restarted.runtime.suspendedByHostReason, suspensionReason);
        expect(ClientSuspensionStateStore.updatedAt, suspendedAt);
        await _expectStoredAndMirrored('client_suspended_by_host_v1', 'true');
        await _expectStoredAndMirrored(
          'client_suspended_by_host_reason_v1',
          suspensionReason,
        );
        await _expectStoredAndMirrored(
          'client_suspended_by_host_updated_at_v1',
          suspendedAt!.toIso8601String(),
        );
        final identitySettings =
            await _readKey('settings', 'app_identity_v1');
        final identityMirror =
            await _readKey('local_key_values', 'app_identity_v1');
        expect(identityMirror, identitySettings);
        expect(
          (jsonDecode(identitySettings) as Map<String, dynamic>)['deviceRole'],
          'client',
        );

        await restarted.runtime.clearSuspendedByHost();
        expect(restarted.runtime.isSuspendedByHost, isFalse);
        final clearedAt = ClientSuspensionStateStore.updatedAt;
        expect(clearedAt, isNotNull);
        await _expectStoredAndMirrored('client_suspended_by_host_v1', 'false');
        await _expectStoredAndMirrored('client_suspended_by_host_reason_v1', '');
        clearedAtIso = clearedAt!.toIso8601String();
        await _expectStoredAndMirrored(
          'client_suspended_by_host_updated_at_v1',
          clearedAtIso,
        );
      } finally {
        await restarted.runtime.prepareForShutdown();
        restarted.dispose();
      }

      await support.shutdownPhase5SqliteStoreForTesting();
      await _reopenValidatedSqlite();
      final afterClear = AppStore();
      try {
        await afterClear.runtime.initialize();
        expect(afterClear.runtime.identity.isClient, isTrue);
        expect(afterClear.runtime.isSuspendedByHost, isFalse);
        expect(afterClear.runtime.suspendedByHostReason, isEmpty);
        await _expectStoredAndMirrored('client_suspended_by_host_v1', 'false');
        await _expectStoredAndMirrored('client_suspended_by_host_reason_v1', '');
        await _expectStoredAndMirrored(
          'client_suspended_by_host_updated_at_v1',
          clearedAtIso,
        );
      } finally {
        await afterClear.runtime.prepareForShutdown();
        afterClear.dispose();
      }
    },
  );
}
