import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'startup recovery retry does not enqueue a duplicate delta after cursor failure',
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
      await store.sync.recoverPhase8AccountingSyncAfterStartup();

      final deltas = store.sync.changes
          .where((change) => change.entityType == 'cash_accounting_delta')
          .toList(growable: false);
      expect(deltas.length, initialDeltaCount + 1);
      final accountRows =
          (deltas.last.payload['collections'] as Map)['accountingAccounts']
              as List<dynamic>;
      expect(
        accountRows.whereType<Map>().any(
          (row) => row['id'] == account.id && row['code'] == account.code,
        ),
        isTrue,
      );
    },
  );
}
