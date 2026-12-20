import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/models/purchase_item.dart';
import 'package:ventio/models/sale_item.dart';
import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  test(
    'service-level no-stock return credits the customer without restoring inventory (R01)',
    () async {
      final store = await support.readyPhase5SqliteStore();
      addTearDown(support.shutdownPhase5SqliteStoreForTesting);
      const productId = 'audit-nonstock-return-product';
      await store.catalog.addOrUpdateProduct(support.phase5Product(
        id: productId,
        code: 'AUD-NONSTOCK-RETURN',
        stock: 0,
        price: 10,
        cost: 4,
      ));
      await store.commerce.createPurchase(
        supplierId: 'audit-nonstock-return-supplier',
        supplierName: 'Audit no-stock return supplier',
        receiveNow: true,
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        items: const <PurchaseItem>[
          PurchaseItem(
            productId: productId,
            productName: 'No-stock return item',
            quantity: 5,
            unitCost: 4,
          ),
        ],
      );
      final sale = await store.commerce.createSale(
        customerId: 'audit-nonstock-return-customer',
        customerName: 'Audit no-stock return customer',
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        items: const <SaleItem>[
          SaleItem(
            productId: productId,
            productName: 'No-stock return item',
            quantity: 2,
            unitPrice: 10,
            unitCost: 4,
          ),
        ],
      );
      final before = await store.inventory.totalStockFromSqlite(productId);
      final note = await store.commerce.returnSale(
        sale.id,
        restoreStock: false,
      );
      final after = await store.inventory.totalStockFromSqlite(productId);
      final moves = await SqliteMigrationManager.database!.customSelect(
        '''SELECT COUNT(*) AS count FROM stock_movements
           WHERE reference_id = ?''',
        variables: <Variable<Object>>[Variable<String>(note.id)],
      ).getSingle();
      expect(note.amount, 20);
      expect(after, before);
      expect(moves.read<int>('count'), 0);
    },
  );
}
