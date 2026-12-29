import 'dart:io';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/purchase.dart';
import 'package:ventio/models/purchase_item.dart';
import 'package:ventio/models/supplier.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

String _source(String path) =>
    File(path).readAsStringSync().replaceAll('\r\n', '\n');

Future<void> _grantPurchaseAccess(AppStore store) =>
    store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'r17-purchase-receiver',
        fullName: 'R17 Purchase Receiver',
        username: 'r17-purchase-receiver',
        passwordHash: '',
        roleId: 'r17-purchase-receiver-role',
        extraPermissions: <String>{
          AppPermission.purchasesManage,
          AppPermission.productsCreate,
          AppPermission.suppliersManage,
          AppPermission.suppliersPaymentManage,
          AppPermission.cashBoxManage,
        },
      ),
      currentRole: 'r17-purchase-receiver-role',
      permissions: const <String>{
        AppPermission.purchasesManage,
        AppPermission.productsCreate,
        AppPermission.suppliersManage,
        AppPermission.suppliersPaymentManage,
        AppPermission.cashBoxManage,
      },
      rememberLogin: false,
    );

Future<void> _openCashDrawer(AppStore store) async {
  final storeId = store.runtime.identity.storeId;
  final branchId = store.runtime.identity.branchId;
  final deviceId = store.sync.deviceId;
  await AccountingService.createCashLocation(
    name: 'R17 concurrent receipt drawer',
    type: 'cash_drawer',
    code: 'R17-PUR005-CASH-DRAWER',
    isDefault: true,
    storeId: storeId,
    branchId: branchId,
    deviceId: deviceId,
    createdBy: 'R17 Purchase Receiver',
  );
  final row = await SqliteMigrationManager.database!.customSelect(
    "SELECT id FROM cash_locations WHERE code = 'R17-PUR005-CASH-DRAWER' AND deleted_at = ''",
  ).getSingle();
  final drawerId = row.read<String>('id');
  await AccountingService.recordOpeningCashLocationBalance(
    cashLocationId: drawerId,
    amount: 100,
    storeId: storeId,
    branchId: branchId,
    createdBy: 'R17 Purchase Receiver',
    notes: 'R17 concurrent receipt cash fixture',
  );
  await AccountingService.openCashDrawer(
    authorization: store,
    drawerNo: 'R17-PUR005-CASH-DRAWER',
    openingBalance: 100,
    cashLocationId: drawerId,
    openedBy: 'R17 Purchase Receiver',
    openedByUserId: 'r17-purchase-receiver',
    storeId: storeId,
    branchId: branchId,
    deviceId: deviceId,
  );
}

Future<Purchase> _draft(AppStore store, String suffix) =>
    store.commerce.createPurchase(
      supplierId: 'r17-purchase-receive-supplier',
      supplierName: 'R17 Receive Supplier',
      items: const <PurchaseItem>[
        PurchaseItem(
          productId: 'r17-purchase-receive-product',
          productName: 'R17 Receive Product',
          quantity: 2,
          unitCost: 3,
        ),
      ],
      receiveNow: false,
      paymentStatus: 'credit',
      paymentMethod: 'Credit',
      requestId: 'r17-pur005-draft-$suffix',
    );

Future<Map<String, int>> _receiptCounts(String purchaseId) async {
  final db = SqliteMigrationManager.database!;
  Future<int> count(String sql) async {
    final row = await db.customSelect(
      sql,
      variables: <Variable<Object>>[Variable<String>(purchaseId)],
    ).getSingle();
    return (row.data['n'] as num).toInt();
  }

  return <String, int>{
    'receivedPurchase': await count(
      "SELECT COUNT(*) AS n FROM purchases WHERE id = ? AND status = 'Received' AND deleted_at = ''",
    ),
    'movements': await count(
      "SELECT COUNT(*) AS n FROM stock_movements WHERE reference_id = ? AND movement_type = 'purchase_receive' AND deleted_at = ''",
    ),
    'costLayers': await count(
      "SELECT COUNT(*) AS n FROM inventory_cost_layers WHERE purchase_id = ? AND deleted_at = ''",
    ),
    'journals': await count(
      "SELECT COUNT(*) AS n FROM journal_entries WHERE reference_type = 'purchase' AND reference_id = ? AND status = 'posted' AND deleted_at = ''",
    ),
    'journalLines': await count(
      "SELECT COUNT(*) AS n FROM journal_lines WHERE entry_id IN (SELECT id FROM journal_entries WHERE reference_type = 'purchase' AND reference_id = ? AND status = 'posted' AND deleted_at = '')",
    ),
    'supplierLedger': await count(
      "SELECT COUNT(*) AS n FROM account_transactions WHERE reference_id = ? AND transaction_type = 'purchaseInvoice' AND deleted_at = ''",
    ),
    'receiveEvents': await count(
      "SELECT COUNT(*) AS n FROM sync_events WHERE entity_type = 'purchase' AND entity_id = ? AND operation = 'receive'",
    ),
    'receiveQueue': await count(
      "SELECT COUNT(*) AS n FROM sync_queue q JOIN sync_events e ON e.id = q.change_id WHERE e.entity_type = 'purchase' AND e.entity_id = ? AND e.operation = 'receive'",
    ),
    'paymentCacheEvents': await count(
      "SELECT COUNT(*) AS n FROM sync_events WHERE entity_type = 'purchase' AND entity_id = ? AND operation = 'payment_cache_update'",
    ),
  };
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test('overlapping receipt commits one complete receipt per purchase', () async {
    final store = await support.readyPhase5SqliteStore();
    await _grantPurchaseAccess(store);
    await _openCashDrawer(store);
    await store.commerce.addOrUpdateSupplier(const Supplier(
      id: 'r17-purchase-receive-supplier',
      name: 'R17 Receive Supplier',
      phone: '',
      address: '',
      notes: '',
    ));
    await store.catalog.addOrUpdateProduct(support.phase5Product(
      id: 'r17-purchase-receive-product',
      code: 'R17-PURCHASE-RECEIVE-P',
      name: 'R17 Receive Product',
      stock: 0,
      cost: 3,
    ));
    var first = await _draft(store, 'same');
    first = await store.commerce.updatePurchaseDraft(
      purchaseId: first.id,
      expectedVersion: first.version,
      supplierId: 'r17-purchase-receive-supplier',
      supplierName: 'R17 Receive Supplier',
      items: first.items,
      paymentStatus: 'paid',
      paymentMethod: 'Cash',
      paidAmount: 0,
    );
    final independent = await _draft(store, 'independent');

    await Future.wait(<Future<void>>[
      store.commerce.receivePurchase(first.id),
      store.commerce.receivePurchase(first.id),
    ]);

    expect(await _receiptCounts(first.id), <String, int>{
      'receivedPurchase': 1,
      'movements': 1,
      'costLayers': 1,
      'journals': 1,
      'journalLines': 2,
      'supplierLedger': 1,
      'receiveEvents': 1,
      'receiveQueue': 1,
      'paymentCacheEvents': 1,
    });
    expect(
      await store.inventory.totalStockFromSqlite('r17-purchase-receive-product'),
      2,
    );

    await store.commerce.receivePurchase(independent.id);
    expect(await _receiptCounts(independent.id), <String, int>{
      'receivedPurchase': 1,
      'movements': 1,
      'costLayers': 1,
      'journals': 1,
      'journalLines': 2,
      'supplierLedger': 1,
      'receiveEvents': 1,
      'receiveQueue': 1,
      'paymentCacheEvents': 0,
    });
    expect(
      await store.inventory.totalStockFromSqlite('r17-purchase-receive-product'),
      4,
    );

    final source = _source('lib/data/app_store_purchases_receipt.dart');
    expect(source, contains('receiptAlreadyCompleted = true;'));
    expect(source, contains('await BusinessSqliteStore.readPurchases(sqliteDb)'));
    expect(source, contains('if (authoritativePurchase.isReceived ||'));
    expect(source, contains('await _saveDirty(sync: true);'));
    expect(
      source.indexOf('if (authoritativePurchase.isReceived ||'),
      lessThan(source.indexOf('await AccountingService.validatePurchasePayment(')),
    );
  });
}
