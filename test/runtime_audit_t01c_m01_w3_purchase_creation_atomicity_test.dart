import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/models/purchase_item.dart';
import 'package:ventio/models/supplier.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  test(
    'draft purchase creation rolls back header and side effects when line insert fails',
    () async {
      final store = await support.readyPhase5SqliteStore();
      addTearDown(support.shutdownPhase5SqliteStoreForTesting);
      final database = SqliteMigrationManager.database!;
      const productId = 'm01-w3-purchase-atomic-product';
      const supplierId = 'm01-w3-purchase-atomic-supplier';
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: productId,
          code: 'M01-W3-PUR-ATOMIC',
          name: 'M01 W3 atomic purchase product',
          stock: 0,
          price: 17,
          cost: 6,
        ),
      );
      await store.commerce.addOrUpdateSupplier(
        const Supplier(
          id: supplierId,
          name: 'M01 W3 atomic purchase supplier',
          phone: '',
          address: '',
          notes: '',
        ),
      );
      final purchasesBefore = await database.customSelect(
        'SELECT COUNT(*) AS n FROM purchases',
      ).getSingle();
      final itemsBefore = await database.customSelect(
        'SELECT COUNT(*) AS n FROM purchase_items',
      ).getSingle();
      final syncBefore = await database.customSelect(
        "SELECT COUNT(*) AS n FROM sync_events WHERE entity_type = 'purchase'",
      ).getSingle();
      final inMemoryPurchasesBefore = store.commerce.purchases.length;

      await database.customStatement('''
        CREATE TRIGGER m01_w3_reject_draft_purchase_item
        BEFORE INSERT ON purchase_items
        WHEN NEW.product_id = '$productId'
        BEGIN
          SELECT RAISE(ABORT, 'M01 W3 injected purchase item failure');
        END
      ''');

      await expectLater(
        store.commerce.createPurchase(
          supplierId: supplierId,
          supplierName: 'M01 W3 atomic purchase supplier',
          items: const <PurchaseItem>[
            PurchaseItem(
              productId: productId,
              productName: 'M01 W3 atomic purchase product',
              quantity: 2,
              unitCost: 6,
            ),
          ],
          receiveNow: false,
          paymentStatus: 'credit',
          paymentMethod: 'Credit',
        ),
        throwsA(
          predicate<Object>(
            (error) => error.toString().contains(
              'M01 W3 injected purchase item failure',
            ),
          ),
        ),
      );

      final purchasesAfter = await database.customSelect(
        'SELECT COUNT(*) AS n FROM purchases',
      ).getSingle();
      final itemsAfter = await database.customSelect(
        'SELECT COUNT(*) AS n FROM purchase_items',
      ).getSingle();
      final syncAfter = await database.customSelect(
        "SELECT COUNT(*) AS n FROM sync_events WHERE entity_type = 'purchase'",
      ).getSingle();
      expect(purchasesAfter.read<int>('n'), purchasesBefore.read<int>('n'));
      expect(itemsAfter.read<int>('n'), itemsBefore.read<int>('n'));
      expect(syncAfter.read<int>('n'), syncBefore.read<int>('n'));
      expect(store.commerce.purchases.length, inMemoryPurchasesBefore);
      expect(await store.inventory.totalStockFromSqlite(productId), 0);
    },
  );
}
