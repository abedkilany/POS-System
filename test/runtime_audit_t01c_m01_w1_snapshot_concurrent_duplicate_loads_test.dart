import 'dart:convert';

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
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUX-068.concurrency independent stores backfill each posted document once',
    () async {
      const customerId = 'm01-w1-snapshot-race-customer';
      const supplierId = 'm01-w1-snapshot-race-supplier';
      const productId = 'm01-w1-snapshot-race-product';
      final seedStore = await support.readyPhase5SqliteStore();
      await seedStore.commerce.addOrUpdateCustomer(
        const Customer(
          id: customerId,
          name: 'M01 W1 Snapshot Race Customer',
          phone: '',
          address: '',
        ),
      );
      await seedStore.commerce.addOrUpdateSupplier(
        const Supplier(
          id: supplierId,
          name: 'M01 W1 Snapshot Race Supplier',
          phone: '',
          address: '',
          notes: '',
        ),
      );
      await seedStore.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: productId,
          code: 'M01-W1-SNAPSHOT-RACE',
          name: 'M01 W1 Snapshot Race Product',
          stock: 0,
          price: 19,
          cost: 7,
        ),
      );
      final sale = await seedStore.commerce.createSale(
        customerId: customerId,
        customerName: 'M01 W1 Snapshot Race Customer',
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        items: const <SaleItem>[
          SaleItem(
            productId: productId,
            productName: 'M01 W1 Snapshot Race Product',
            quantity: 2,
            unitPrice: 19,
          ),
        ],
      );
      final purchase = await seedStore.commerce.createPurchase(
        supplierId: supplierId,
        supplierName: 'M01 W1 Snapshot Race Supplier',
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        items: const <PurchaseItem>[
          PurchaseItem(
            productId: productId,
            productName: 'M01 W1 Snapshot Race Product',
            quantity: 3,
            unitCost: 7,
          ),
        ],
      );

      final database = SqliteMigrationManager.database!;
      await database.customUpdate(
        "UPDATE sales SET posted_snapshot_json = '' WHERE id = ?",
        variables: <Variable<Object>>[Variable<String>(sale.id)],
      );
      await database.customUpdate(
        "UPDATE purchases SET posted_snapshot_json = '' WHERE id = ?",
        variables: <Variable<Object>>[Variable<String>(purchase.id)],
      );

      final storeA = AppStore();
      final storeB = AppStore();
      addTearDown(storeA.dispose);
      addTearDown(storeB.dispose);
      await Future.wait<void>(<Future<void>>[
        storeA.commerce.ensureSalesLoaded(),
        storeB.commerce.ensureSalesLoaded(),
        storeA.commerce.ensurePurchasesLoaded(),
        storeB.commerce.ensurePurchasesLoaded(),
      ]);

      final sales = await database.customSelect(
        'SELECT id, posted_snapshot_json FROM sales WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(sale.id)],
      ).get();
      final purchases = await database.customSelect(
        'SELECT id, posted_snapshot_json FROM purchases WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(purchase.id)],
      ).get();
      final saleModelA = storeA.commerce.sales.singleWhere(
        (item) => item.id == sale.id,
      );
      final saleModelB = storeB.commerce.sales.singleWhere(
        (item) => item.id == sale.id,
      );
      final purchaseModelA = storeA.commerce.purchases.singleWhere(
        (item) => item.id == purchase.id,
      );
      final purchaseModelB = storeB.commerce.purchases.singleWhere(
        (item) => item.id == purchase.id,
      );

      expect(sales, hasLength(1));
      expect(purchases, hasLength(1));
      final saleSnapshot = jsonDecode(
        sales.single.read<String>('posted_snapshot_json'),
      ) as Map<String, dynamic>;
      final purchaseSnapshot = jsonDecode(
        purchases.single.read<String>('posted_snapshot_json'),
      ) as Map<String, dynamic>;
      expect(saleSnapshot['documentId'], sale.id);
      expect(saleSnapshot['documentType'], 'sale');
      expect(saleSnapshot['party']['id'], customerId);
      expect(saleSnapshot['totals']['grandTotal'], 38);
      expect(purchaseSnapshot['documentId'], purchase.id);
      expect(purchaseSnapshot['documentType'], 'purchase_invoice');
      expect(purchaseSnapshot['party']['id'], supplierId);
      expect(purchaseSnapshot['totals']['grandTotal'], 21);
      expect(
        saleModelA.postedSnapshot?.toJson(),
        saleModelB.postedSnapshot?.toJson(),
      );
      expect(saleModelA.postedSnapshot, isNotNull);
      expect(
        purchaseModelA.postedSnapshot?.toJson(),
        purchaseModelB.postedSnapshot?.toJson(),
      );
      expect(purchaseModelA.postedSnapshot, isNotNull);
    },
  );
}
