import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/purchase.dart';
import 'package:ventio/models/purchase_item.dart';
import 'package:ventio/models/sensitive_action.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

const _drawerCode = 'AUD-R06-RETURN-REFUND';

Future<void> _openRefundDrawer(AppStore store) async {
  final storeId = store.runtime.identity.storeId;
  final branchId = store.runtime.identity.branchId;
  final deviceId = store.sync.deviceId;
  await AccountingService.createCashLocation(
    name: 'Audit purchase-return refund drawer',
    type: 'cash_drawer',
    code: _drawerCode,
    isDefault: true,
    storeId: storeId,
    branchId: branchId,
    deviceId: deviceId,
    createdBy: 'Audit owner',
  );
  final row = await SqliteMigrationManager.database!.customSelect(
    "SELECT id FROM cash_locations WHERE code = ? AND deleted_at = '' LIMIT 1",
    variables: const <Variable<Object>>[
      Variable<String>(_drawerCode),
    ],
  ).getSingle();
  final drawerId = row.read<String>('id');
  await AccountingService.recordOpeningCashLocationBalance(
    cashLocationId: drawerId,
    amount: 100,
    storeId: storeId,
    branchId: branchId,
    createdBy: 'Audit owner',
    notes: 'Disposable R06 refund fixture',
  );
  await AccountingService.openCashDrawer(
    authorization: store,
    drawerNo: _drawerCode,
    openingBalance: 100,
    cashLocationId: drawerId,
    openedBy: 'Audit owner',
    openedByUserId: store.security.activeUser!.id,
    storeId: storeId,
    branchId: branchId,
    deviceId: deviceId,
  );
}

Future<Purchase> _createPurchaseReturn(AppStore store) async {
  await store.catalog.addOrUpdateProduct(
    support.phase5Product(
      id: 'audit-r06-product',
      code: 'AUD-R06',
      stock: 0,
      price: 10,
      cost: 4,
    ),
  );
  final purchase = await store.commerce.createPurchase(
    supplierId: 'audit-r06-supplier',
    supplierName: 'Audit supplier',
    receiveNow: true,
    paymentStatus: 'credit',
    paymentMethod: 'Credit',
    items: const <PurchaseItem>[
      PurchaseItem(
        productId: 'audit-r06-product',
        productName: 'Coffee',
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
        productId: 'audit-r06-product',
        productName: 'Coffee',
        quantity: 10,
        unitCost: 4,
      ),
    ],
    reason: 'Disposable supplier return refund fixture',
  );
}

Future<double> _refundTotal(String returnId) async {
  final row = await SqliteMigrationManager.database!.customSelect(
    '''
    SELECT COALESCE(SUM(amount), 0) AS total
    FROM cash_ledger_transactions
    WHERE type = 'supplier_refund'
      AND direction = 'in'
      AND reference_type = 'purchase_return_refund'
      AND reference_id LIKE ?
      AND reversal_of_id = ''
      AND deleted_at = ''
    ''',
    variables: <Variable<Object>>[
      Variable<String>('$returnId:%'),
    ],
  ).getSingle();
  return (row.data['total'] as num? ?? 0).toDouble();
}

Future<List<Map<String, Object?>>> _refundRows(String returnId) async {
  final rows = await SqliteMigrationManager.database!.customSelect(
    '''
    SELECT id, amount, idempotency_key, reference_id
    FROM cash_ledger_transactions
    WHERE type = 'supplier_refund'
      AND direction = 'in'
      AND reference_type = 'purchase_return_refund'
      AND reference_id LIKE ?
      AND reversal_of_id = ''
      AND deleted_at = ''
    ORDER BY id
    ''',
    variables: <Variable<Object>>[
      Variable<String>('$returnId:%'),
    ],
  ).get();
  return rows.map((row) => Map<String, Object?>.from(row.data)).toList();
}

Future<int> _refundJournalCount(String returnId) async {
  final row = await SqliteMigrationManager.database!.customSelect(
    '''
    SELECT COUNT(*) AS n
    FROM journal_entries
    WHERE reference_type = 'purchase_return_refund'
      AND reference_id LIKE ?
      AND status = 'posted'
      AND deleted_at = ''
    ''',
    variables: <Variable<Object>>[
      Variable<String>('$returnId:%'),
    ],
  ).getSingle();
  return (row.data['n'] as num).toInt();
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'purchase-return refund replay returns its original amount after entitlement is used',
    () async {
      final store = await support.readyPhase5SqliteStore();
      await _openRefundDrawer(store);
      final returned = await _createPurchaseReturn(store);
      const refundKey = 'r06-return-refund-replay';

      final refundable =
          await store.commerce.refundablePurchaseReturnCashAmount(returned.id);
      expect(refundable, 40);
      final first = await store.commerce.refundPurchaseReturnCash(
        purchaseReturnId: returned.id,
        amount: 40,
        idempotencyKey: refundKey,
        date: DateTime.utc(2026, 12, 20),
      );
      final retry = await store.commerce.refundPurchaseReturnCash(
        purchaseReturnId: returned.id,
        amount: 40,
        idempotencyKey: refundKey,
        date: DateTime.utc(2026, 12, 20),
      );
      final rows = await _refundRows(returned.id);

      expect(first, 40);
      expect(retry, 40);
      expect(rows, hasLength(1));
      expect(await _refundTotal(returned.id), 40);
      expect(await _refundJournalCount(returned.id), 1);
    },
  );

  test(
    'concurrent purchase-return refunds cannot spend the same entitlement twice',
    () async {
      final store = await support.readyPhase5SqliteStore();
      await _openRefundDrawer(store);
      final returned = await _createPurchaseReturn(store);

      Future<Object> refund(String key) async {
        try {
          return await store.commerce.refundPurchaseReturnCash(
            purchaseReturnId: returned.id,
            amount: 40,
            idempotencyKey: key,
            date: DateTime.utc(2026, 12, 20),
          );
        } catch (error) {
          return error;
        }
      }

      final results = await Future.wait<Object>(<Future<Object>>[
        refund('r06-return-refund-concurrent-a'),
        refund('r06-return-refund-concurrent-b'),
      ]);
      final positiveResults = results.whereType<double>().where((x) => x > 0);
      final rows = await _refundRows(returned.id);

      expect(positiveResults, isNotEmpty);
      expect(await _refundTotal(returned.id), 40);
      expect(rows, hasLength(1));
      expect(await _refundJournalCount(returned.id), 1);
    },
  );
}
