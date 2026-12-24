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

  test('created cheque is absent from accounting sync snapshot families',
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

    await AccountingService.createCheque(
      chequeNo: 'M01W3-SYNC-GAP',
      direction: 'issued',
      partyType: 'supplier',
      partyId: 'm01w3-sync-gap-supplier',
      partyName: 'M01 W3 Sync Gap Supplier',
      bankName: 'M01 W3 Test Bank',
      dueDate: DateTime.utc(2026, 8, 27),
      amount: 32.10,
    );
    await mutationCapture.future;

    final db = SqliteMigrationManager.database!;
    final cheque = await db.customSelect(
      "SELECT id, cheque_no, amount FROM cheques "
      "WHERE cheque_no = 'M01W3-SYNC-GAP'",
    ).getSingle();
    expect(cheque.read<double>('amount'), 32.10);
    expect(
      LocalDatabaseService.phase8AccountingSnapshotTables
          .containsValue('cheques'),
      isFalse,
    );

    final events = await db.customSelect(
      "SELECT payload_json FROM sync_events "
      "WHERE entity_type = 'cash_accounting_delta'",
    ).get();
    final collections = <Map<String, dynamic>>[];
    for (final event in events) {
      final payload = jsonDecode(event.read<String>('payload_json'))
          as Map<String, dynamic>;
      collections.add(payload['collections'] as Map<String, dynamic>);
    }
    expect(collections.every((snapshot) => !snapshot.containsKey('cheques')),
        isTrue);
  });
}
