import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/models/purchase.dart';
import 'package:ventio/models/purchase_item.dart';
import 'package:ventio/models/sensitive_action.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

const _drawerCode = 'R12-A02-W1-PUR012';

Future<void> _openRefundDrawer(store) async {
  final storeId = store.runtime.identity.storeId;
  final branchId = store.runtime.identity.branchId;
  final deviceId = store.sync.deviceId;
  await AccountingService.createCashLocation(
    name: 'R12 purchase return refund drawer',
    type: 'cash_drawer',
    code: _drawerCode,
    isDefault: true,
    storeId: storeId,
    branchId: branchId,
    deviceId: deviceId,
    createdBy: 'R12 owner',
  );
  final row = await SqliteMigrationManager.database!.customSelect(
    "SELECT id FROM cash_locations WHERE code = ? AND deleted_at = '' LIMIT 1",
    variables: const <Variable<Object>>[Variable<String>(_drawerCode)],
  ).getSingle();
  final drawerId = row.read<String>('id');
  await AccountingService.recordOpeningCashLocationBalance(
    cashLocationId: drawerId,
    amount: 100,
    storeId: storeId,
    branchId: branchId,
    createdBy: 'R12 owner',
    notes: 'R12 purchase return refund fixture',
  );
  await AccountingService.openCashDrawer(
    authorization: store,
    drawerNo: _drawerCode,
    openingBalance: 100,
    cashLocationId: drawerId,
    openedBy: 'R12 owner',
    openedByUserId: store.security.activeUser!.id,
    storeId: storeId,
    branchId: branchId,
    deviceId: deviceId,
  );
}

Future<Purchase> _createPurchaseReturn(store, String suffix) async {
  final productId = 'r12-pur012-product-$suffix';
  await store.catalog.addOrUpdateProduct(
    support.phase5Product(
      id: productId,
      code: 'R12-PUR012-$suffix',
      stock: 0,
      price: 10,
      cost: 4,
    ),
  );
  final purchase = await store.commerce.createPurchase(
    supplierId: 'r12-pur012-supplier-$suffix',
    supplierName: 'R12 PUR-012 supplier',
    receiveNow: true,
    paymentStatus: 'credit',
    paymentMethod: 'Credit',
    items: <PurchaseItem>[
      PurchaseItem(
        productId: productId,
        productName: 'R12 PUR-012 coffee',
        quantity: 10,
        unitCost: 4,
      ),
    ],
  );
  final authorized = await store.security.authorizeSensitiveAction(
    action: SensitiveAction.purchaseReverse,
    password: 'OwnerPass123',
  );
  expect(authorized, isTrue);
  return store.commerce.createPurchaseReturn(
    sourcePurchaseId: purchase.id,
    items: <PurchaseItem>[
      PurchaseItem(
        sourceLineId: purchase.items.single.lineId,
        productId: productId,
        productName: 'R12 PUR-012 coffee',
        quantity: 10,
        unitCost: 4,
      ),
    ],
    reason: 'R12 purchase return refund fixture',
  );
}

Future<int> _refundRows(String returnId) async {
  final row = await SqliteMigrationManager.database!.customSelect(
    '''
    SELECT COUNT(*) AS n FROM cash_ledger_transactions
    WHERE type = 'supplier_refund' AND direction = 'in'
      AND reference_type = 'purchase_return_refund'
      AND reference_id LIKE ? AND reversal_of_id = '' AND deleted_at = ''
    ''',
    variables: <Variable<Object>>[Variable<String>('$returnId:%')],
  ).getSingle();
  return (row.data['n'] as num).toInt();
}

Future<int> _refundJournals(String returnId) async {
  final row = await SqliteMigrationManager.database!.customSelect(
    '''
    SELECT COUNT(*) AS n FROM journal_entries
    WHERE reference_type = 'purchase_return_refund'
      AND reference_id LIKE ? AND status = 'posted' AND deleted_at = ''
    ''',
    variables: <Variable<Object>>[Variable<String>('$returnId:%')],
  ).getSingle();
  return (row.data['n'] as num).toInt();
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  // Assigned case ID: AUD-T01C-R12-A02-W1-PUR012-RETRY-IDEMPOTENCY
  test('same keyed purchase return refund replays after entitlement is spent',
      () async {
    final store = await support.readyPhase5SqliteStore();
    await _openRefundDrawer(store);
    final returned = await _createPurchaseReturn(store, 'replay');
    const key = 'r12-pur012-same-intent';

    final first = await store.commerce.refundPurchaseReturnCash(
      purchaseReturnId: returned.id,
      amount: 40,
      idempotencyKey: key,
    );
    final replay = await store.commerce.refundPurchaseReturnCash(
      purchaseReturnId: returned.id,
      amount: 40,
      idempotencyKey: key,
    );

    expect(first, 40);
    expect(replay, 40);
    expect(await _refundRows(returned.id), 1);
    expect(await _refundJournals(returned.id), 1);
  });

  // Assigned case ID: AUD-T01C-R12-A02-W1-PUR012-CONCURRENCY
  test('different concurrent refund keys cannot overspend return entitlement',
      () async {
    final store = await support.readyPhase5SqliteStore();
    await _openRefundDrawer(store);
    final returned = await _createPurchaseReturn(store, 'concurrent');

    final results = await Future.wait<double>(<Future<double>>[
      store.commerce.refundPurchaseReturnCash(
        purchaseReturnId: returned.id,
        amount: 40,
        idempotencyKey: 'r12-pur012-concurrent-a',
      ),
      store.commerce.refundPurchaseReturnCash(
        purchaseReturnId: returned.id,
        amount: 40,
        idempotencyKey: 'r12-pur012-concurrent-b',
      ),
    ]);

    expect(results.reduce((sum, value) => sum + value), 40);
    expect(await _refundRows(returned.id), 1);
    expect(await _refundJournals(returned.id), 1);
    expect(
      await store.commerce.refundablePurchaseReturnCashAmount(returned.id),
      0,
    );
  });
}
