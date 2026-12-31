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

  test('replayed accounting mutation scan does not duplicate its sync event',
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
      name: 'M01 W3 Sync Replay Drawer',
      type: 'cash_drawer',
      code: 'M01W3-SYNC-REPLAY',
      accountId: 'acc_cash',
      storeId: 'ST-PHASE5',
      branchId: 'BR-PHASE5',
      deviceId: 'm01w3-sync-replay-device',
      createdBy: 'M01 W3 test actor',
    );
    await mutationCapture.future;

    await store.sync.recordPhase8AccountingMutationForSync();
    await store.sync.recordPhase8AccountingMutationForSync();

    final db = SqliteMigrationManager.database!;
    final location = await db.customSelect(
      "SELECT id FROM cash_locations "
      "WHERE code = 'M01W3-SYNC-REPLAY' AND deleted_at = ''",
    ).getSingle();
    final locationId = location.read<String>('id');
    final events = await db.customSelect(
      "SELECT payload_json FROM sync_events "
      "WHERE entity_type = 'cash_accounting_delta'",
    ).get();
    var matchingRows = 0;
    for (final event in events) {
      final payload = jsonDecode(event.read<String>('payload_json'))
          as Map<String, dynamic>;
      final collections = payload['collections'] as Map<String, dynamic>;
      final locations = collections['cashLocations'] as List<dynamic>? ??
          const <dynamic>[];
      matchingRows += locations.where((row) {
        final value = row as Map<String, dynamic>;
        return value['id'] == locationId &&
            value['code'] == 'M01W3-SYNC-REPLAY';
      }).length;
    }
    expect(matchingRows, 1);
  });
}
