import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/purchase_item.dart';
import 'package:ventio/models/sale_item.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  late AppStore store;

  setUp(() async {
    store = await support.readyPhase5SqliteStore();
  });

  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'sale cancel rejects missing identity and replay leaves its reversal unchanged',
    () async {
      await expectLater(
        store.commerce.cancelSale('m01-w1-missing-sale-cancel'),
        throwsA(isA<ArgumentError>()),
      );
      const productId = 'm01-w1-sale-cancel-boundary-product';
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: productId,
          code: 'M01-W1-CANCEL-BOUNDARY',
          name: 'M01 W1 cancel boundary item',
          stock: 0,
          price: 10,
          cost: 4,
        ),
      );
      await store.commerce.createPurchase(
        supplierId: 'm01-w1-sale-cancel-supplier',
        supplierName: 'M01 W1 cancel supplier',
        receiveNow: true,
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        items: const <PurchaseItem>[
          PurchaseItem(
            productId: productId,
            productName: 'M01 W1 cancel boundary item',
            quantity: 5,
            unitCost: 4,
          ),
        ],
      );
      final sale = await store.commerce.createSale(
        customerId: 'm01-w1-sale-cancel-customer',
        customerName: 'M01 W1 cancel customer',
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        items: const <SaleItem>[
          SaleItem(
            productId: productId,
            productName: 'M01 W1 cancel boundary item',
            quantity: 2,
            unitPrice: 10,
          ),
        ],
      );
      await store.commerce.cancelSale(sale.id);
      final stockAfterFirstCancel =
          await store.inventory.totalStockFromSqlite(productId);
      final db = SqliteMigrationManager.database!;
      final cancelled = await db.customSelect(
        'SELECT status, payment_status, paid_amount FROM sales WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(sale.id)],
      ).getSingle();
      expect(cancelled.read<String>('status'), 'Cancelled');
      expect(cancelled.read<String>('payment_status'), 'cancelled');
      expect(cancelled.read<double>('paid_amount'), 0);
      expect(stockAfterFirstCancel, 5);
      final reversalRows = await db.customSelect(
        'SELECT id, reversed_entry_id FROM journal_entries '
        "WHERE status IN ('posted', 'reversed') AND deleted_at = '' "
        'AND (reference_type = \'sale\' AND reference_id = ? '
        'OR reversed_entry_id IN (SELECT id FROM journal_entries '
        "WHERE reference_type = 'sale' AND reference_id = ?))",
        variables: <Variable<Object>>[
          Variable<String>(sale.id),
          Variable<String>(sale.id),
        ],
      ).get();
      expect(reversalRows, isNotEmpty);
      final reversalCount = reversalRows.length;

      await store.commerce.cancelSale(sale.id);

      expect(await store.inventory.totalStockFromSqlite(productId),
          stockAfterFirstCancel);
      final afterReplay = await db.customSelect(
        'SELECT status, payment_status, paid_amount FROM sales WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(sale.id)],
      ).getSingle();
      expect(afterReplay.read<String>('status'), 'Cancelled');
      expect(afterReplay.read<String>('payment_status'), 'cancelled');
      expect(afterReplay.read<double>('paid_amount'), 0);
      final reversalRowsAfterReplay = await db.customSelect(
        'SELECT id FROM journal_entries '
        "WHERE status IN ('posted', 'reversed') AND deleted_at = '' "
        'AND (reference_type = \'sale\' AND reference_id = ? '
        'OR reversed_entry_id IN (SELECT id FROM journal_entries '
        "WHERE reference_type = 'sale' AND reference_id = ?))",
        variables: <Variable<Object>>[
          Variable<String>(sale.id),
          Variable<String>(sale.id),
        ],
      ).get();
      expect(reversalRowsAfterReplay, hasLength(reversalCount));


      final saleWithReturn = await store.commerce.createSale(
        customerId: 'm01-w1-sale-cancel-return-customer',
        customerName: 'M01 W1 cancel return customer',
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        items: const <SaleItem>[
          SaleItem(
            productId: productId,
            productName: 'M01 W1 cancel boundary item',
            quantity: 1,
            unitPrice: 10,
          ),
        ],
      );
      await store.commerce.returnSale(
        saleWithReturn.id,
        returnedQuantities: const <String, double>{productId: 1},
      );
      final stockAfterReturn =
          await store.inventory.totalStockFromSqlite(productId);
      await expectLater(
        store.commerce.cancelSale(saleWithReturn.id),
        throwsA(isA<StateError>()),
      );
      expect(await store.inventory.totalStockFromSqlite(productId),
          stockAfterReturn);
    },
  );
}
