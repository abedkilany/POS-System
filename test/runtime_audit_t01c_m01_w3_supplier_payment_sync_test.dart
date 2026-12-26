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
      amount: 22.75,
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
    expect(persistedVoucher.read<double>('amount'), 22.75);
    expect(persistedVoucher.read<String>('status'), 'posted');

    final applicationChanges = store.sync.changes
        .where((change) => change.entityType == 'cash_accounting_delta')
        .toList(growable: false);
    expect(applicationChanges, isNotEmpty);
    final applicationVoucherIds = applicationChanges
        .expand((change) =>
            ((change.payload['collections'] as Map)['paymentVouchers'] as List))
        .whereType<Map>()
        .map((row) => row['id'].toString())
        .toSet();
    expect(applicationVoucherIds, contains(voucherId));

    final persistedSyncState = await db.customSelect(
      "SELECT value FROM settings WHERE key = 'sync_changes_v1'",
    ).getSingle();
    final persistedChanges = (jsonDecode(
      persistedSyncState.read<String>('value'),
    ) as List<dynamic>)
        .whereType<Map>()
        .where((change) => change['entityType'] == 'cash_accounting_delta')
        .toList(growable: false);
    final persistedVoucherIds = persistedChanges
        .expand((change) =>
            (((change['payload'] as Map)['collections'] as Map)
                ['paymentVouchers'] as List))
        .whereType<Map>()
        .map((row) => row['id'].toString())
        .toSet();
    expect(persistedVoucherIds, contains(voucherId));
  });
}
