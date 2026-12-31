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
    'AUX-029.concurrency overlapping startup recovery captures one accounting delta',
    () async {
      final store = await support.readyPhase5SqliteStore();
      await store.sync.ensureLoaded();
      final beforeCount = store.sync.changes
          .where((change) => change.entityType == 'cash_accounting_delta')
          .length;
      final account = await AccountingService.createAccount(
        code: 'M01-W1-AUX029-CONCURRENCY',
        name: 'M01 W1 concurrent sync recovery account',
        type: 'expense',
        normalBalance: 'debit',
      );
      await LocalDatabaseService.setString(
        'phase8_accounting_sync_cursor_v1',
        DateTime.utc(2000).toIso8601String(),
      );
      final database = SqliteMigrationManager.database!;
      await database.customStatement('''
        CREATE TABLE m01_w1_recovery_cursor_observations (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          cursor_value TEXT NOT NULL
        )
        ''');
      await database.customStatement('''
        CREATE TRIGGER m01_w1_observe_recovery_cursor_inserts
        AFTER INSERT ON settings
        WHEN NEW.key = 'phase8_accounting_sync_cursor_v1'
        BEGIN
          INSERT INTO m01_w1_recovery_cursor_observations(cursor_value)
          VALUES (NEW.value);
        END
        ''');
      await database.customStatement('''
        CREATE TRIGGER m01_w1_observe_recovery_cursor_updates
        AFTER UPDATE ON settings
        WHEN OLD.key = 'phase8_accounting_sync_cursor_v1'
          AND NEW.key = 'phase8_accounting_sync_cursor_v1'
        BEGIN
          INSERT INTO m01_w1_recovery_cursor_observations(cursor_value)
          VALUES (NEW.value);
        END
        ''');

      await Future.wait<void>(<Future<void>>[
        store.sync.recoverPhase8AccountingSyncAfterStartup(),
        store.sync.recoverPhase8AccountingSyncAfterStartup(),
        store.sync.recoverPhase8AccountingSyncAfterStartup(),
        store.sync.recoverPhase8AccountingSyncAfterStartup(),
      ]);
      Future<int> cursorUpdateCount() async {
        final row = await database.customSelect(
          'SELECT COUNT(*) AS n FROM m01_w1_recovery_cursor_observations',
        ).getSingle();
        return row.read<int>('n');
      }

      var cursorUpdates = await cursorUpdateCount();
      for (var attempt = 0; cursorUpdates < 2 && attempt < 250; attempt++) {
        await Future<void>.delayed(const Duration(milliseconds: 1));
        cursorUpdates = await cursorUpdateCount();
      }
      // The first update belongs to the awaited capture. A second persisted
      // update is the follow-up capture launched with unawaited from finally.
      expect(cursorUpdates, greaterThanOrEqualTo(2));

      final deltas = store.sync.changes
          .where((change) => change.entityType == 'cash_accounting_delta')
          .toList(growable: false);
      expect(deltas.length, beforeCount + 1);
      final accountRows =
          (deltas.last.payload['collections'] as Map)['accountingAccounts']
              as List<dynamic>;
      expect(
        accountRows.whereType<Map>().any(
          (row) => row['id'] == account.id && row['code'] == account.code,
        ),
        isTrue,
      );

      final persisted = await SqliteMigrationManager.database!.customSelect(
        'SELECT value FROM settings WHERE key = ?',
        variables: const <Variable<Object>>[
          Variable<String>('sync_changes_v1'),
        ],
      ).getSingle();
      final persistedChanges =
          jsonDecode(persisted.read<String>('value')) as List<dynamic>;
      final persistedDeltas = persistedChanges
          .whereType<Map>()
          .where((change) => change['entityType'] == 'cash_accounting_delta')
          .toList(growable: false);
      expect(persistedDeltas, hasLength(beforeCount + 1));
      final persistedPayload = persistedDeltas.last['payload'] as Map;
      final persistedAccountRows = (persistedPayload['collections'] as Map)
          ['accountingAccounts'] as List<dynamic>;
      expect(
        persistedAccountRows.whereType<Map>().any(
          (row) => row['id'] == account.id && row['code'] == account.code,
        ),
        isTrue,
      );
      final changeId = deltas.last.id;
      final durableQueue = await SqliteMigrationManager.database!.customSelect(
        'SELECT change_id, status FROM sync_queue WHERE change_id = ?',
        variables: <Variable<Object>>[Variable<String>(changeId)],
      ).get();
      expect(durableQueue, hasLength(1));
      expect(durableQueue.single.read<String>('change_id'), changeId);
      expect(durableQueue.single.read<String>('status'), 'pending');
      final cursor = await SqliteMigrationManager.database!.customSelect(
        'SELECT value FROM settings WHERE key = ?',
        variables: const <Variable<Object>>[
          Variable<String>('phase8_accounting_sync_cursor_v1'),
        ],
      ).getSingle();
      expect(DateTime.tryParse(cursor.read<String>('value')), isNotNull);
    },
  );
}
