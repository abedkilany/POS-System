import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUX-029.failure_atomicity cursor failure persists delta then retry duplicates it',
    () async {
      final store = await support.readyPhase5SqliteStore();
      await store.sync.ensureLoaded();
      final account = await AccountingService.createAccount(
        code: 'M01-W1-AUX029-ATOMICITY',
        name: 'M01 W1 sync recovery atomicity account',
        type: 'expense',
        normalBalance: 'debit',
      );
      final database = SqliteMigrationManager.database!;
      final initialDeltaCount = store.sync.changes
          .where((change) => change.entityType == 'cash_accounting_delta')
          .length;
      Future<List<Map<String, dynamic>>> persistedDeltas() async {
        final row = await database.customSelect(
          'SELECT value FROM settings WHERE key = ?',
          variables: const <Variable<Object>>[
            Variable<String>('sync_changes_v1'),
          ],
        ).getSingle();
        return (jsonDecode(row.read<String>('value')) as List<dynamic>)
            .whereType<Map>()
            .map((item) => Map<String, dynamic>.from(item))
            .where((item) => item['entityType'] == 'cash_accounting_delta')
            .toList(growable: false);
      }

      expect(await persistedDeltas(), hasLength(initialDeltaCount));
      await LocalDatabaseService.setString(
        'phase8_accounting_sync_cursor_v1',
        DateTime.utc(2000).toIso8601String(),
      );
      await database.customStatement('''
        CREATE TRIGGER m01_w1_reject_sync_cursor_insert
        BEFORE INSERT ON settings
        WHEN NEW.key = 'phase8_accounting_sync_cursor_v1'
        BEGIN
          SELECT RAISE(ABORT, 'M01 W1 injected sync cursor failure');
        END
        ''');
      await database.customStatement('''
        CREATE TRIGGER m01_w1_reject_sync_cursor_update
        BEFORE UPDATE ON settings
        WHEN NEW.key = 'phase8_accounting_sync_cursor_v1'
        BEGIN
          SELECT RAISE(ABORT, 'M01 W1 injected sync cursor failure');
        END
        ''');

      await expectLater(
        store.sync.recoverPhase8AccountingSyncAfterStartup(),
        throwsA(anything),
      );
      await database.customStatement(
          'DROP TRIGGER IF EXISTS m01_w1_reject_sync_cursor_insert');
      await database.customStatement(
          'DROP TRIGGER IF EXISTS m01_w1_reject_sync_cursor_update');

      final afterFailure = store.sync.changes
          .where((change) => change.entityType == 'cash_accounting_delta')
          .toList(growable: false);
      expect(afterFailure, hasLength(initialDeltaCount + 1));
      final persistedAfterFailure = await persistedDeltas();
      expect(persistedAfterFailure, hasLength(initialDeltaCount + 1));
      final firstPersistedFailureEvent = persistedAfterFailure.last;
      expect(firstPersistedFailureEvent['id'], afterFailure.last.id);
      final persistedCollections =
          firstPersistedFailureEvent['payload']['collections'] as Map;
      final persistedAccountRows =
          persistedCollections['accountingAccounts'] as List<dynamic>;
      expect(
        persistedAccountRows.whereType<Map>().any(
          (row) => row['id'] == account.id && row['code'] == account.code,
        ),
        isTrue,
      );
      final cursorAfterFailure = await database.customSelect(
        'SELECT value FROM settings WHERE key = ?',
        variables: const <Variable<Object>>[
          Variable<String>('phase8_accounting_sync_cursor_v1'),
        ],
      ).getSingle();
      expect(
        cursorAfterFailure.read<String>('value'),
        DateTime.utc(2000).toIso8601String(),
      );
      final queueAfterFailure = await database.customSelect(
        'SELECT change_id, status FROM sync_queue WHERE change_id = ?',
        variables: <Variable<Object>>[
          Variable<String>(afterFailure.last.id),
        ],
      ).get();
      expect(queueAfterFailure, hasLength(1));
      expect(queueAfterFailure.single.read<String>('status'), 'pending');

      await store.sync.recoverPhase8AccountingSyncAfterStartup();

      final deltas = store.sync.changes
          .where((change) => change.entityType == 'cash_accounting_delta')
          .toList(growable: false);
      expect(deltas.length, initialDeltaCount + 2);
      final retryEvents = deltas.skip(initialDeltaCount).toList();
      expect(retryEvents, hasLength(2));
      final persistedAfterRetry = await persistedDeltas();
      expect(persistedAfterRetry, hasLength(initialDeltaCount + 2));
      expect(
        persistedAfterRetry.skip(initialDeltaCount).map((event) => event['id']),
        unorderedEquals(retryEvents.map((event) => event.id)),
      );
      for (final event in retryEvents) {
        final accountRows =
            (event.payload['collections'] as Map)['accountingAccounts']
                as List<dynamic>;
        expect(
          accountRows.whereType<Map>().any(
            (row) => row['id'] == account.id && row['code'] == account.code,
          ),
          isTrue,
        );
        final queue = await database.customSelect(
          'SELECT change_id FROM sync_queue WHERE change_id = ?',
          variables: <Variable<Object>>[Variable<String>(event.id)],
        ).get();
        expect(queue, hasLength(1));
      }
    },
  );
}
