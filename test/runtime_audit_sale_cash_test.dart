import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/purchase_item.dart';
import 'package:ventio/models/sale_item.dart';

import 'app_store_workflow_test.dart' as cash_fixture;
import 'phase5_manufacturing_transfer_test.dart' as support;

Future<(AppStore, String, String)> _seed() async {
  final store = await support.readyPhase5SqliteStore();
  final drawer = await cash_fixture.seedOpenCashDrawerForStore(store);
  await store.catalog.addOrUpdateProduct(support.phase5Product(
    id: 'audit-cash-p', code: 'AUD-CASH', stock: 0, price: 10, cost: 4));
  await store.commerce.createPurchase(supplierId: 'audit-s', supplierName: 'Supplier',
    receiveNow: true, paymentMethod: 'Credit', paymentStatus: 'credit',
    items: const [PurchaseItem(productId: 'audit-cash-p', productName: 'Coffee',
      quantity: 10, unitCost: 4)]);
  final sale = await store.commerce.createSale(customerId: 'audit-c',
    customerName: 'Customer', paymentMethod: 'Credit', paymentStatus: 'credit',
    items: const [SaleItem(productId: 'audit-cash-p', productName: 'Coffee',
      quantity: 3, unitPrice: 10)]);
  return (store, sale.id, drawer);
}

Future<double> _balance(String drawer) async {
  final row = await SqliteMigrationManager.database!.customSelect(
    'SELECT current_balance FROM cash_locations WHERE id = ?',
    variables: <Variable<Object>>[Variable<String>(drawer)]).getSingle();
  return (row.data['current_balance'] as num).toDouble();
}

Future<int> _cashCount() async {
  final row = await SqliteMigrationManager.database!.customSelect(
    'SELECT COUNT(*) AS n FROM cash_ledger_transactions').getSingle();
  return (row.data['n'] as num).toInt();
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test('partial receipt retry does not duplicate cash or customer credit', () async {
    final (store, saleId, drawer) = await _seed();
    final initialCount = await _cashCount();
    Future<void> pay() async {
      await store.commerce.settleSalePayment(saleId: saleId, amount: 10,
        paymentMethod: 'Cash', idempotencyKey: 'audit-receipt-partial');
    }
    await pay();
    expect(await _balance(drawer), 1010);
    expect(await _cashCount(), initialCount + 1);
    await pay();
    expect(await _balance(drawer), 1010);
    expect(await _cashCount(), initialCount + 1);
    await store.accounting.refreshFromSqlite();
    expect(store.accounting.accountBalance('customer', 'audit-c'), 20);
  });

  test('retry of final receipt remains idempotent after balance reaches zero', () async {
    final (store, saleId, drawer) = await _seed();
    final initialCount = await _cashCount();
    Future<void> pay() async {
      await store.commerce.settleSalePayment(saleId: saleId, amount: 30,
        paymentMethod: 'Cash', idempotencyKey: 'audit-receipt-full');
    }
    await pay();
    await pay();
    expect(await _balance(drawer), 1030);
    expect(await _cashCount(), initialCount + 1);
  });

  test('cancel does not refund cash until an explicit refund is requested', () async {
    final (store, saleId, drawer) = await _seed();
    await store.commerce.settleSalePayment(saleId: saleId, amount: 30,
      paymentMethod: 'Cash', idempotencyKey: 'audit-receipt');
    await store.commerce.cancelSale(saleId);
    expect(await _balance(drawer), 1030);
    final refunded = await store.commerce.refundSaleCash(saleId: saleId,
      amount: 30, idempotencyKey: 'audit-refund');
    expect(refunded, 30);
    expect(await _balance(drawer), 1000);
    final before = await _cashCount();
    await store.commerce.refundSaleCash(saleId: saleId, amount: 30,
      idempotencyKey: 'audit-refund');
    expect(await _cashCount(), before);
    expect(await _balance(drawer), 1000);
  });
}
