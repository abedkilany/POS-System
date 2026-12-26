// AUD-T01C-M01-W3-ACC012-SYNC-GAP
import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(() async {
    AccountingService.setMutationListener(null);
    await support.shutdownPhase5SqliteStoreForTesting();
  });

  test('settled cheque status is absent from the accounting sync payload',
      () async {
    final store = await support.readyPhase5SqliteStore();
    await store.sync.ensureLoaded();
    await store.sync.recoverPhase8AccountingSyncAfterStartup();
    await AccountingService.createCheque(
      chequeNo: 'M01-W3-ACC012-SYNC-GAP',
      direction: 'issued',
      partyType: 'supplier',
      partyId: 'm01-w3-acc012-sync-supplier',
      partyName: 'M01 W3 settled cheque sync supplier',
      bankName: 'M01 W3 Bank',
      dueDate: DateTime.utc(2030, 5, 19),
      amount: 52.75,
      storeId: store.runtime.identity.storeId,
      branchId: store.runtime.identity.branchId,
    );
    final db = SqliteMigrationManager.database!;
    final before = await db.customSelect(
      "SELECT id, status FROM cheques "
      "WHERE cheque_no = 'M01-W3-ACC012-SYNC-GAP'",
    ).getSingle();
    final chequeId = before.read<String>('id');
    expect(before.read<String>('status'), 'pending');

    final captures = <Future<void>>[];
    AccountingService.setMutationListener(() {
      captures.add(store.sync.recordPhase8AccountingMutationForSync());
    });
    await AccountingService.settleCheque(chequeId: chequeId);
    await Future.wait<void>(List<Future<void>>.of(captures));
    final after = await db.customSelect(
      'SELECT id, amount, status FROM cheques WHERE id = ?',
      variables: <Variable<Object>>[Variable<String>(chequeId)],
    ).getSingle();
    expect(after.read<String>('id'), chequeId);
    expect(after.read<double>('amount'), 52.75);
    expect(after.read<String>('status'), 'cleared');

    final events = store.sync.changes
        .where((change) => change.entityType == 'cash_accounting_delta')
        .toList(growable: false);
    expect(events, isNotEmpty);
    expect(
      (events.last.payload['collections'] as Map).containsKey('cheques'),
      isFalse,
    );
    final state = await db.customSelect(
      "SELECT value FROM settings WHERE key = 'sync_changes_v1'",
    ).getSingle();
    final serialized = (jsonDecode(state.read<String>('value')) as List<dynamic>)
        .whereType<Map>()
        .where((event) => event['entityType'] == 'cash_accounting_delta')
        .toList(growable: false);
    expect(serialized, isNotEmpty);
    expect(
      (((serialized.last['payload'] as Map)['collections'] as Map)
              .containsKey('cheques')),
      isFalse,
    );
  });
}
