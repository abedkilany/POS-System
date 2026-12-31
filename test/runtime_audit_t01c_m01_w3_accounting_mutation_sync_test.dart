import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'phase5_manufacturing_transfer_test.dart' as phase5;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('committed cash location mutation enters the accounting sync payload',
      () async {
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
      name: 'M01 W3 Sync Mutation Drawer',
      type: 'cash_drawer',
      code: 'M01W3-SYNC-MUTATION',
      accountId: 'acc_cash',
      storeId: 'ST-PHASE5',
      branchId: 'BR-PHASE5',
      deviceId: 'm01w3-sync-device',
      createdBy: 'M01 W3 test actor',
    );
    await mutationCapture.future;

    final db = SqliteMigrationManager.database!;
    final location = await db.customSelect(
      "SELECT id, code, name FROM cash_locations "
      "WHERE code = 'M01W3-SYNC-MUTATION' AND deleted_at = ''",
    ).getSingle();
    final locationId = location.read<String>('id');
    final rows = await db.customSelect(
      "SELECT payload_json FROM sync_events "
      "WHERE entity_type = 'cash_accounting_delta'",
    ).get();
    final payloads = rows
        .map((row) => jsonDecode(row.read<String>('payload_json'))
            as Map<String, dynamic>)
        .toList(growable: false);
    final syncedLocations = payloads
        .expand((payload) =>
            ((payload['collections'] as Map<String, dynamic>)['cashLocations']
                as List<dynamic>? ??
            const <dynamic>[]))
        .cast<Map<String, dynamic>>()
        .toList(growable: false);

    expect(location.read<String>('name'), 'M01 W3 Sync Mutation Drawer');
    expect(
      syncedLocations.any((row) =>
          row['id'] == locationId && row['code'] == 'M01W3-SYNC-MUTATION'),
      isTrue,
    );
  });
}
