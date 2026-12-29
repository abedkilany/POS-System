import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';
import 'package:ventio/data/app_store.dart';

void main() {
  test(
    'reopened app startup retains recovered accounting state without duplicating its outbox event',
    () async {
      final directory =
          await Directory.systemTemp.createTemp('audit-r17-a06-aux010-restart-');
      final databaseFile = File('${directory.path}/startup-restart.sqlite');
      addTearDown(() async {
        await LocalDatabaseService.resetForTesting();
        if (await directory.exists()) {
          await directory.delete(recursive: true);
        }
      });

      final cursor = DateTime.now().toUtc().subtract(const Duration(minutes: 2));
      final committedAt = cursor.add(const Duration(minutes: 1));
      final firstDatabase = VentioDriftDatabase(NativeDatabase(databaseFile));
      await firstDatabase.initializeFoundation();
      await LocalDatabaseService.useSqliteDatabaseForTesting(firstDatabase);
      await LocalDatabaseService.setString(
        'phase8_accounting_sync_cursor_v1',
        cursor.toIso8601String(),
      );
      await LocalDatabaseService.setString(
        'app_identity_v1',
        jsonEncode(<String, dynamic>{
          'storeId': 'store-1',
          'branchId': 'main',
          'deviceId': 'dev-p8-client',
          'deviceName': 'Phase 8 Client',
          'platform': 'windows',
          'deviceRole': 'client',
          'appRole': 'store',
          'syncMode': 'directConnected',
          'hostDeviceId': 'host-p8',
          'controlPlaneTenantId': '',
          'deviceToken': 'phase8-token',
          'storeEpoch': 1,
          'activeSyncTransport': 'direct',
        }),
      );
      await LocalDatabaseService.flushPendingWrites();
      await firstDatabase.customInsert(
        '''
        INSERT INTO cash_locations
          (id, code, name, type, account_id, current_balance, created_at, updated_at,
           store_id, branch_id, device_id)
        VALUES ('drawer-restart', 'DRAW-RES', 'Restart Recovery Drawer',
                'cash_drawer', 'acc_cash', 125, ?, ?, 'store-1', 'main', 'dev-p8-client')
        ''',
        variables: <Variable<Object>>[
          Variable<String>(committedAt.toIso8601String()),
          Variable<String>(committedAt.toIso8601String()),
        ],
      );

      final firstStore = AppStore();
      try {
        await firstStore.runtime.initialize(hydrateHeavyData: false);
        await firstStore.sync.recoverPhase8AccountingSyncAfterStartup();
      } finally {
        firstStore.dispose();
      }
      await LocalDatabaseService.resetForTesting();

      final reopenedDatabase = VentioDriftDatabase(NativeDatabase(databaseFile));
      await reopenedDatabase.initializeFoundation();
      await LocalDatabaseService.useSqliteDatabaseForTesting(reopenedDatabase);
      final restartedStore = AppStore();
      try {
        await restartedStore.runtime.initialize(hydrateHeavyData: false);
        await restartedStore.sync.recoverPhase8AccountingSyncAfterStartup();

        final accountingChanges = restartedStore.sync.changes
            .where((change) => change.entityType == 'cash_accounting_delta')
            .toList(growable: false);
        expect(accountingChanges, hasLength(1));
        final payload = accountingChanges.single.payload['collections'] as
            Map<String, dynamic>;
        expect(
          (payload['cashLocations'] as List<dynamic>).any(
            (row) => (row as Map<String, dynamic>)['id'] == 'drawer-restart',
          ),
          isTrue,
        );
        expect(
          restartedStore.sync.queue
              .where((item) => item.changeId == accountingChanges.single.id)
              .length,
          1,
        );
        final persistedCursor = DateTime.parse(
          LocalDatabaseService.getString('phase8_accounting_sync_cursor_v1')!,
        ).toUtc();
        expect(persistedCursor.isAfter(committedAt), isTrue);
      } finally {
        restartedStore.dispose();
      }
    },
  );

  test(
    'startup recovery reads a file-backed accounting row and persists its outbox and cursor',
    () async {
      final directory =
          await Directory.systemTemp.createTemp('audit-r17-a06-aux010-');
      final databaseFile = File('${directory.path}/startup.sqlite');
      final database = VentioDriftDatabase(NativeDatabase(databaseFile));
      await database.initializeFoundation();
      await LocalDatabaseService.useSqliteDatabaseForTesting(database);
      addTearDown(() async {
        await LocalDatabaseService.resetForTesting();
        if (await directory.exists()) {
          await directory.delete(recursive: true);
        }
      });

      final cursor = DateTime.now().toUtc().subtract(const Duration(minutes: 2));
      final committedAt = cursor.add(const Duration(minutes: 1));
      await LocalDatabaseService.setString(
        'phase8_accounting_sync_cursor_v1',
        cursor.toIso8601String(),
      );
      await LocalDatabaseService.setString(
        'app_identity_v1',
        jsonEncode(<String, dynamic>{
          'storeId': 'store-1',
          'branchId': 'main',
          'deviceId': 'dev-p8-client',
          'deviceName': 'Phase 8 Client',
          'platform': 'windows',
          'deviceRole': 'client',
          'appRole': 'store',
          'syncMode': 'directConnected',
          'hostDeviceId': 'host-p8',
          'controlPlaneTenantId': '',
          'deviceToken': 'phase8-token',
          'storeEpoch': 1,
          'activeSyncTransport': 'direct',
        }),
      );
      await LocalDatabaseService.flushPendingWrites();
      await database.customInsert(
        '''
        INSERT INTO cash_locations
          (id, code, name, type, account_id, current_balance, created_at, updated_at,
           store_id, branch_id, device_id)
        VALUES ('drawer-physical', 'DRAW-PHY', 'Physical Recovery Drawer',
                'cash_drawer', 'acc_cash', 125, ?, ?, 'store-1', 'main', 'dev-p8-client')
        ''',
        variables: <Variable<Object>>[
          Variable<String>(committedAt.toIso8601String()),
          Variable<String>(committedAt.toIso8601String()),
        ],
      );

      final store = AppStore();
      try {
        await store.runtime.initialize(hydrateHeavyData: false);
        await store.sync.recoverPhase8AccountingSyncAfterStartup();
      } finally {
        store.dispose();
      }

      await LocalDatabaseService.resetForTesting();
      final observer = VentioDriftDatabase(NativeDatabase(databaseFile));
      try {
        final persistedCursor = await observer.customSelect(
          "SELECT value FROM local_key_values WHERE key = 'phase8_accounting_sync_cursor_v1'",
        ).getSingle();
        expect(
          DateTime.parse(persistedCursor.read<String>('value')).isAfter(cursor),
          isTrue,
        );

        final persistedChange = await observer.customSelect(
          '''
          SELECT payload_json FROM pending_sync_changes
          WHERE entity_type = 'cash_accounting_delta'
          ''',
        ).getSingle();
        final payload = jsonDecode(
          persistedChange.read<String>('payload_json'),
        ) as Map<String, dynamic>;
        final cashLocations = payload['collections'] as Map<String, dynamic>;
        expect(
          (cashLocations['cashLocations'] as List<dynamic>).any(
            (row) => (row as Map<String, dynamic>)['id'] == 'drawer-physical',
          ),
          isTrue,
        );

        final persistedQueue = await observer.customSelect(
          '''
          SELECT q.status FROM sync_queue q
          JOIN pending_sync_changes p ON p.event_id = q.change_id
          WHERE p.entity_type = 'cash_accounting_delta'
          ''',
        ).getSingle();
        expect(persistedQueue.read<String>('status'), 'pending');
      } finally {
        await observer.close();
      }
    },
  );
}
