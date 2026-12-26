import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/models/supplier.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(() async {
    AccountingService.setMutationListener(null);
    await support.shutdownPhase5SqliteStoreForTesting();
  });

  // AUD-T01C-M01-W3-SUP004-SYNC
  test('supplier on-account payment is included in the accounting sync event',
      () async {
    final store = await support.readyPhase5SqliteStore();
    const supplierId = 'm01-w3-sup004-sync-supplier';
    const paymentKey = 'm01-w3-sup004-sync-payment';
    await store.commerce.addOrUpdateSupplier(
      const Supplier(
        id: supplierId,
        name: 'M01 W3 supplier sync fixture',
        phone: '',
        address: '',
        notes: '',
      ),
    );
    await store.sync.ensureLoaded();
    await store.sync.recoverPhase8AccountingSyncAfterStartup();

    final captureCalls = <Future<void>>[];
    AccountingService.setMutationListener(() {
      captureCalls.add(store.sync.recordPhase8AccountingMutationForSync());
    });
    await store.accounting.settleAccountPayment(
      accountType: 'supplier',
      accountId: supplierId,
      accountName: 'M01 W3 supplier sync fixture',
      amount: 23.40,
      paymentMethod: 'Bank transfer',
      referenceNo: 'M01-W3-SUP004-SYNC',
      date: DateTime.utc(2030, 4, 20),
      idempotencyKey: paymentKey,
    );
    await Future.wait<void>(List<Future<void>>.of(captureCalls));

    final db = SqliteMigrationManager.database!;
    final persistedVoucher = await db.customSelect(
      'SELECT id, supplier_id, amount, status FROM payment_vouchers '
      'WHERE idempotency_key = ? AND deleted_at = \'\'',
      variables: const <Variable<Object>>[Variable<String>(paymentKey)],
    ).getSingle();
    final voucherId = persistedVoucher.read<String>('id');
    expect(persistedVoucher.read<String>('supplier_id'), supplierId);
    expect(persistedVoucher.read<double>('amount'), 23.40);
    expect(persistedVoucher.read<String>('status'), 'posted');

    final applicationChanges = store.sync.changes
        .where((change) => change.entityType == 'cash_accounting_delta')
        .toList(growable: false);
    expect(applicationChanges, isNotEmpty);
    final applicationVoucherRows = applicationChanges
        .expand((change) =>
            ((change.payload['collections'] as Map)['paymentVouchers'] as List))
        .whereType<Map>()
        .where((row) => row['id'].toString() == voucherId)
        .toList(growable: false);
    expect(applicationVoucherRows, hasLength(1));
    expect(applicationVoucherRows.single['supplier_id'], supplierId);
    expect(applicationVoucherRows.single['amount'], 23.40);
    expect(applicationVoucherRows.single['status'], 'posted');

    final persistedJournal = await db.customSelect(
      "SELECT id, status, reference_type, reference_id FROM journal_entries "
      "WHERE reference_type = 'payment_voucher' AND reference_id = ? "
      "AND deleted_at = ''",
      variables: <Variable<Object>>[Variable<String>(voucherId)],
    ).getSingle();
    final journalId = persistedJournal.read<String>('id');
    expect(persistedJournal.read<String>('status'), 'posted');
    final applicationJournalRows = applicationChanges
        .expand((change) =>
            ((change.payload['collections'] as Map)['journalEntries'] as List))
        .whereType<Map>()
        .where((row) => row['id'].toString() == journalId)
        .toList(growable: false);
    expect(applicationJournalRows, hasLength(1));
    expect(applicationJournalRows.single['status'], 'posted');
    expect(applicationJournalRows.single['reference_id'], voucherId);

    final persistedSyncState = await db.customSelect(
      "SELECT value FROM settings WHERE key = 'sync_changes_v1'",
    ).getSingle();
    final persistedChanges = (jsonDecode(
      persistedSyncState.read<String>('value'),
    ) as List<dynamic>)
        .whereType<Map>()
        .where((change) => change['entityType'] == 'cash_accounting_delta')
        .toList(growable: false);
    final persistedVoucherRows = persistedChanges
        .expand((change) =>
            (((change['payload'] as Map)['collections'] as Map)
                ['paymentVouchers'] as List))
        .whereType<Map>()
        .where((row) => row['id'].toString() == voucherId)
        .toList(growable: false);
    expect(persistedVoucherRows, hasLength(1));
    expect(persistedVoucherRows.single['supplier_id'], supplierId);
    expect(persistedVoucherRows.single['amount'], 23.40);
    expect(persistedVoucherRows.single['status'], 'posted');
    final persistedJournalRows = persistedChanges
        .expand((change) =>
            (((change['payload'] as Map)['collections'] as Map)
                ['journalEntries'] as List))
        .whereType<Map>()
        .where((row) => row['id'].toString() == journalId)
        .toList(growable: false);
    expect(persistedJournalRows, hasLength(1));
    expect(persistedJournalRows.single['status'], 'posted');
    expect(persistedJournalRows.single['reference_id'], voucherId);
  });
}
