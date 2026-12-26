// AUD-T01C-M01-W3-ACC011-SYNC-GAP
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

  test('persisted cheque is absent from the accounting sync snapshot', () async {
    final store = await support.readyPhase5SqliteStore();
    await store.sync.ensureLoaded();
    await store.sync.recoverPhase8AccountingSyncAfterStartup();

    final captures = <Future<void>>[];
    AccountingService.setMutationListener(() {
      captures.add(store.sync.recordPhase8AccountingMutationForSync());
    });
    await AccountingService.createCheque(
      chequeNo: 'M01-W3-ACC011-SYNC-GAP',
      direction: 'issued',
      partyType: 'supplier',
      partyId: 'm01-w3-acc011-supplier',
      partyName: 'M01 W3 sync gap supplier',
      bankName: 'M01 W3 Bank',
      dueDate: DateTime.utc(2030, 5, 18),
      amount: 41.25,
      storeId: store.runtime.identity.storeId,
      branchId: store.runtime.identity.branchId,
    );
    await Future.wait<void>(List<Future<void>>.of(captures));

    final db = SqliteMigrationManager.database!;
    final persistedCheque = await db.customSelect(
      "SELECT id, amount, status FROM cheques "
      "WHERE cheque_no = 'M01-W3-ACC011-SYNC-GAP'",
    ).getSingle();
    expect(persistedCheque.read<double>('amount'), 41.25);
    expect(persistedCheque.read<String>('status'), 'pending');

    final events = store.sync.changes
        .where((change) => change.entityType == 'cash_accounting_delta')
        .toList(growable: false);
    expect(events, isNotEmpty);
    final collections = events.last.payload['collections'] as Map;
    expect(collections.containsKey('cheques'), isFalse);

    final syncState = await db.customSelect(
      "SELECT value FROM settings WHERE key = 'sync_changes_v1'",
    ).getSingle();
    final serializedEvents = (jsonDecode(syncState.read<String>('value'))
            as List<dynamic>)
        .whereType<Map>()
        .where((event) => event['entityType'] == 'cash_accounting_delta')
        .toList(growable: false);
    expect(serializedEvents, isNotEmpty);
    final serializedCollections =
        (serializedEvents.last['payload'] as Map)['collections'] as Map;
    expect(serializedCollections.containsKey('cheques'), isFalse);
  });
}
