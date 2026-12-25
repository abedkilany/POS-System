import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/customer.dart';
import 'package:ventio/models/purchase_item.dart';
import 'package:ventio/models/sale_item.dart';
import 'package:ventio/models/supplier.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  late AppStore store;

  setUp(() async {
    store = await support.readyPhase5SqliteStore();
  });

  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUX-068.invalid_boundary malformed nonempty sale snapshot is preserved and not backfilled',
    () async {
      const customerId = 'm01-w1-snapshot-malformed-customer';
      const productId = 'm01-w1-snapshot-malformed-product';
      const malformed = '{"documentId":';
      await store.commerce.addOrUpdateCustomer(const Customer(
        id: customerId,
        name: 'M01 W1 Malformed Snapshot Customer',
        phone: '',
        address: '',
      ));
      await store.catalog.addOrUpdateProduct(support.phase5Product(
        id: productId,
        code: 'M01-W1-SNAPSHOT-MALFORMED',
        name: 'M01 W1 Malformed Snapshot Product',
        stock: 0,
        price: 8,
        cost: 3,
      ));
      final sale = await store.commerce.createSale(
        customerId: customerId,
        customerName: 'M01 W1 Malformed Snapshot Customer',
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        items: const <SaleItem>[
          SaleItem(
            productId: productId,
            productName: 'M01 W1 Malformed Snapshot Product',
            quantity: 1,
            unitPrice: 8,
          ),
        ],
      );
      final database = SqliteMigrationManager.database!;
      await database.customUpdate(
        'UPDATE sales SET posted_snapshot_json = ? WHERE id = ?',
        variables: <Variable<Object>>[
          const Variable<String>(malformed),
          Variable<String>(sale.id),
        ],
      );

      final freshStore = AppStore();
      addTearDown(freshStore.dispose);
      await freshStore.commerce.ensureSalesLoaded();

      final persisted = await database.customSelect(
        'SELECT posted_snapshot_json FROM sales WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(sale.id)],
      ).getSingle();
      expect(persisted.read<String>('posted_snapshot_json'), malformed);
      final loaded = freshStore.commerce.sales.singleWhere(
        (item) => item.id == sale.id,
      );
      expect(loaded.postedSnapshot, isNull);
    },
  );

  test(
    'AUX-068.invalid_boundary malformed nonempty purchase snapshot is preserved and not backfilled',
    () async {
      const supplierId = 'm01-w1-purchase-snapshot-malformed-supplier';
      const productId = 'm01-w1-purchase-snapshot-malformed-product';
      const malformed = '{"documentId":';
      await store.commerce.addOrUpdateSupplier(const Supplier(
        id: supplierId,
        name: 'M01 W1 Malformed Purchase Supplier',
        phone: '',
        address: '',
        notes: '',
      ));
      await store.catalog.addOrUpdateProduct(support.phase5Product(
        id: productId,
        code: 'M01-W1-PURCHASE-SNAPSHOT-MALFORMED',
        name: 'M01 W1 Malformed Purchase Product',
        stock: 0,
        price: 8,
        cost: 3,
      ));
      final purchase = await store.commerce.createPurchase(
        supplierId: supplierId,
        supplierName: 'M01 W1 Malformed Purchase Supplier',
        receiveNow: true,
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        items: const <PurchaseItem>[
          PurchaseItem(
            productId: productId,
            productName: 'M01 W1 Malformed Purchase Product',
            quantity: 1,
            unitCost: 8,
          ),
        ],
      );
      final database = SqliteMigrationManager.database!;
      await database.customUpdate(
        'UPDATE purchases SET posted_snapshot_json = ? WHERE id = ?',
        variables: <Variable<Object>>[
          const Variable<String>(malformed),
          Variable<String>(purchase.id),
        ],
      );

      final freshStore = AppStore();
      addTearDown(freshStore.dispose);
      await freshStore.commerce.ensurePurchasesLoaded();

      final persisted = await database.customSelect(
        'SELECT posted_snapshot_json FROM purchases WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(purchase.id)],
      ).getSingle();
      expect(persisted.read<String>('posted_snapshot_json'), malformed);
      final loaded = freshStore.commerce.purchases.singleWhere(
        (item) => item.id == purchase.id,
      );
      expect(loaded.postedSnapshot, isNull);
    },
  );
}
