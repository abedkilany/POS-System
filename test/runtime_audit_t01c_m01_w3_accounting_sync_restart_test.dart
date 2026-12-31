import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'phase5_manufacturing_transfer_test.dart' as phase5;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('accounting sync event survives reopening the SQLite store', () async {
    final store = await phase5.readyPhase5SqliteStore();
    final mutationCapture = Completer<void>();
    addTearDown(() async {
      AccountingService.setMutationListener(null);
      await phase5.shutdownPhase5SqliteStoreForTesting();
    });
    AccountingService.setMutationListener(() {
      unawaited(store.sync.recordPhase8AccountingMutationForSync().then((_) {
        if (!mutationCapture.isCompleted) mutationCapture.complete();
      }).catchError((Object error, StackTrace stack) {
        if (!mutationCapture.isCompleted) {
          mutationCapture.completeError(error, stack);
        }
      }));
    });

    await AccountingService.createCashLocation(
      name: 'M01 W3 Sync Restart Drawer',
      type: 'cash_drawer',
      code: 'M01W3-SYNC-RESTART',
      accountId: 'acc_cash',
      storeId: 'ST-PHASE5',
      branchId: 'BR-PHASE5',
      deviceId: 'm01w3-sync-restart-device',
      createdBy: 'M01 W3 test actor',
    );
    await mutationCapture.future;

    final beforeRestart = await SqliteMigrationManager.database!.customSelect(
      "SELECT id FROM cash_locations "
      "WHERE code = 'M01W3-SYNC-RESTART' AND deleted_at = ''",
    ).getSingle();
    final locationId = beforeRestart.read<String>('id');
    AccountingService.setMutationListener(null);
    await phase5.shutdownPhase5SqliteStoreForTesting();

    final status =
        await SqliteMigrationManager.initializeFromExistingSqliteIfValidated();
    final reopenedDb = SqliteMigrationManager.database;
    if (!status.sqliteFoundationReady || reopenedDb == null) {
      throw StateError('Accounting sync restart witness did not reopen SQLite.');
    }
    await LocalDatabaseService.useSqliteDatabaseForTesting(reopenedDb);
    await LocalDatabaseService.initialize();

    final persistedLocation = await reopenedDb.customSelect(
      'SELECT id FROM cash_locations WHERE id = ? AND deleted_at = \'\'',
      variables: <Variable<Object>>[Variable<String>(locationId)],
    ).getSingleOrNull();
    expect(persistedLocation?.read<String>('id'), locationId);
    final events = await reopenedDb.customSelect(
      "SELECT payload_json FROM sync_events "
      "WHERE entity_type = 'cash_accounting_delta'",
    ).get();
    final containsLocation = events.any((event) {
      final payload = jsonDecode(event.read<String>('payload_json'))
          as Map<String, dynamic>;
      final collections = payload['collections'] as Map<String, dynamic>;
      final rows = collections['cashLocations'] as List<dynamic>? ??
          const <dynamic>[];
      return rows.any((row) =>
          (row as Map<String, dynamic>)['id'] == locationId &&
          row['code'] == 'M01W3-SYNC-RESTART');
    });
    expect(containsLocation, isTrue);
  });
}
