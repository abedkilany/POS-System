import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/purchase_item.dart';
import 'package:ventio/models/sale_item.dart';

import 'app_store_workflow_test.dart' as cashFixture;
import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  late AppStore store;

  setUp(() async {
    store = await support.readyPhase5SqliteStore();
  });

  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'zero cash refund request rejects without consuming return entitlement',
    () async {
      final drawerId = await cashFixture.seedOpenCashDrawerForStore(store);
      const productId = 'm01-w1-refund-boundary-product';
      await store.catalog.addOrUpdateProduct(support.phase5Product(
        id: productId,
        code: 'M01-W1-REFUND-BOUNDARY',
        name: 'M01 W1 refund boundary item',
        stock: 0,
        price: 10,
        cost: 4,
      ));
      await store.commerce.createPurchase(
        supplierId: 'm01-w1-refund-boundary-supplier',
        supplierName: 'M01 W1 refund boundary supplier',
        receiveNow: true,
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        items: const <PurchaseItem>[
          PurchaseItem(
            productId: productId,
            productName: 'M01 W1 refund boundary item',
            quantity: 10,
            unitCost: 4,
          ),
        ],
      );
      final sale = await store.commerce.createSale(
        customerId: 'm01-w1-refund-boundary-customer',
        customerName: 'M01 W1 refund boundary customer',
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        items: const <SaleItem>[
          SaleItem(
            productId: productId,
            productName: 'M01 W1 refund boundary item',
            quantity: 3,
            unitPrice: 10,
          ),
        ],
      );
      await store.commerce.settleSalePayment(
        saleId: sale.id,
        amount: 30,
        paymentMethod: 'Cash',
        idempotencyKey: 'm01-w1-refund-boundary-receipt',
      );
      await store.commerce.returnSale(
        sale.id,
        returnedQuantities: const <String, double>{productId: 1},
      );
      expect(await store.commerce.refundableSaleCashAmount(sale.id), 10);
      final balanceBefore = (await SqliteMigrationManager.database!.customSelect(
        'SELECT current_balance FROM cash_locations WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(drawerId)],
      ).getSingle()).read<double>('current_balance');

      await expectLater(
        store.commerce.refundSaleCash(
          saleId: sale.id,
          amount: 0,
          idempotencyKey: 'm01-w1-zero-refund-request',
        ),
        throwsA(isA<ArgumentError>()),
      );

      final refunds = await SqliteMigrationManager.database!.customSelect(
        "SELECT id, amount FROM cash_ledger_transactions "
        "WHERE type = 'refund' AND direction = 'out' "
        "AND reference_type = 'sale_refund' AND reference_id LIKE ? "
        "AND deleted_at = ''",
        variables: <Variable<Object>>[Variable<String>('${sale.id}:%')],
      ).get();
      expect(refunds, isEmpty);
      expect(await store.commerce.refundableSaleCashAmount(sale.id), 10);
      final balanceAfter = (await SqliteMigrationManager.database!.customSelect(
        'SELECT current_balance FROM cash_locations WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(drawerId)],
      ).getSingle()).read<double>('current_balance');
      expect(balanceAfter, balanceBefore);
    },
  );
}
