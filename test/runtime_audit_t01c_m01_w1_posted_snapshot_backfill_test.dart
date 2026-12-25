import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/purchases/purchases_page.dart';
import 'package:ventio/features/sales/sales_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/customer.dart';
import 'package:ventio/models/purchase_item.dart';
import 'package:ventio/models/sale_item.dart';
import 'package:ventio/models/supplier.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  late AppStore store;

  setUp(() async {
    store = await support.readyPhase5SqliteStore();
  });

  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'sales page data load backfills a missing posted sale snapshot',
    () async {
      const customerId = 'm01-w1-snapshot-backfill-customer';
      const productId = 'm01-w1-snapshot-backfill-product';
      await store.commerce.addOrUpdateCustomer(
        const Customer(
          id: customerId,
          name: 'M01 W1 Snapshot Backfill Customer',
          phone: '',
          address: '',
        ),
      );
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: productId,
          code: 'M01-W1-SNAPSHOT-BACKFILL',
          name: 'M01 W1 Snapshot Backfill Product',
          stock: 0,
          price: 13,
          cost: 5,
        ),
      );
      final sale = await store.commerce.createSale(
        customerId: customerId,
        customerName: 'M01 W1 Snapshot Backfill Customer',
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        items: const <SaleItem>[
          SaleItem(
            productId: productId,
            productName: 'M01 W1 Snapshot Backfill Product',
            quantity: 2,
            unitPrice: 13,
          ),
        ],
      );
      final saleWithExistingSnapshot = await store.commerce.createSale(
        customerId: customerId,
        customerName: 'M01 W1 Snapshot Backfill Customer',
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        items: const <SaleItem>[
          SaleItem(
            productId: productId,
            productName: 'M01 W1 Snapshot Backfill Product',
            quantity: 1,
            unitPrice: 13,
          ),
        ],
      );
      final deletedSale = await store.commerce.createSale(
        customerId: customerId,
        customerName: 'M01 W1 Snapshot Backfill Customer',
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        items: const <SaleItem>[
          SaleItem(
            productId: productId,
            productName: 'M01 W1 Snapshot Backfill Product',
            quantity: 1,
            unitPrice: 13,
          ),
        ],
      );

      final db = SqliteMigrationManager.database!;
      final existingSaleSnapshotBefore = await db.customSelect(
        'SELECT posted_snapshot_json FROM sales WHERE id = ?',
        variables: <Variable<Object>>[
          Variable<String>(saleWithExistingSnapshot.id),
        ],
      ).getSingle();
      final existingSaleSnapshot =
          existingSaleSnapshotBefore.read<String>('posted_snapshot_json');
      await db.customUpdate(
        'UPDATE sales SET deleted_at = ?, posted_snapshot_json = ? WHERE id = ?',
        variables: <Variable<Object>>[
          const Variable<String>('2026-01-01T00:00:00.000Z'),
          const Variable<String>(''),
          Variable<String>(deletedSale.id),
        ],
      );
      await db.customUpdate(
        "UPDATE sales SET posted_snapshot_json = '' WHERE id = ?",
        variables: <Variable<Object>>[Variable<String>(sale.id)],
      );
      final before = await db.customSelect(
        'SELECT id, invoice_no, customer_id, status, transaction_amount, '
        'posted_snapshot_json FROM sales WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(sale.id)],
      ).getSingle();
      expect(before.read<String>('posted_snapshot_json'), isEmpty);

      final pageLoadStore = AppStore();
      addTearDown(pageLoadStore.dispose);
      await pageLoadStore.commerce.ensureSalesLoaded();

      final after = await db.customSelect(
        'SELECT id, invoice_no, customer_id, status, transaction_amount, '
        'posted_snapshot_json FROM sales WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(sale.id)],
      ).getSingle();
      final snapshotJson = jsonDecode(
        after.read<String>('posted_snapshot_json'),
      ) as Map<String, dynamic>;
      final lines = snapshotJson['lines'] as List<dynamic>;
      final line = lines.single as Map<String, dynamic>;
      final totals = snapshotJson['totals'] as Map<String, dynamic>;
      final party = snapshotJson['party'] as Map<String, dynamic>;

      expect(after.read<String>('id'), sale.id);
      expect(after.read<String>('invoice_no'), sale.invoiceNo);
      expect(after.read<String>('customer_id'), customerId);
      expect(after.read<String>('status'), before.read<String>('status'));
      expect(after.read<double>('transaction_amount'), 26);
      expect(snapshotJson['legacyBackfill'], isTrue);
      expect(snapshotJson['documentType'], 'sale');
      expect(snapshotJson['documentId'], sale.id);
      expect(snapshotJson['documentNumber'], sale.invoiceNo);
      expect(party['id'], customerId);
      expect(party['name'], 'M01 W1 Snapshot Backfill Customer');
      expect(lines, hasLength(1));
      expect(line['productId'], productId);
      expect(line['productName'], 'M01 W1 Snapshot Backfill Product');
      expect(line['quantity'], 2);
      expect(line['unitPrice'], 13);
      expect(line['lineTotal'], 26);
      expect(totals['subtotal'], 26);
      expect(totals['grandTotal'], 26);
      final saleSkipRows = await db.customSelect(
        'SELECT id, deleted_at, posted_snapshot_json FROM sales '
        'WHERE id IN (?, ?) ORDER BY id',
        variables: <Variable<Object>>[
          Variable<String>(saleWithExistingSnapshot.id),
          Variable<String>(deletedSale.id),
        ],
      ).get();
      expect(saleSkipRows, hasLength(2));
      final existingSaleAfter = saleSkipRows.singleWhere(
        (row) => row.read<String>('id') == saleWithExistingSnapshot.id,
      );
      final deletedSaleAfter = saleSkipRows.singleWhere(
        (row) => row.read<String>('id') == deletedSale.id,
      );
      expect(
        existingSaleAfter.read<String>('posted_snapshot_json'),
        existingSaleSnapshot,
      );
      expect(deletedSaleAfter.read<String>('deleted_at'), isNotEmpty);
      expect(deletedSaleAfter.read<String>('posted_snapshot_json'), isEmpty);

      final persistedSnapshot = after.read<String>('posted_snapshot_json');
      final retryStore = AppStore();
      addTearDown(retryStore.dispose);
      await retryStore.commerce.ensureSalesLoaded();
      final afterRetry = await db.customSelect(
        'SELECT COUNT(*) AS row_count FROM sales WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(sale.id)],
      ).getSingle();
      expect(afterRetry.read<int>('row_count'), 1);
      final snapshotAfterRetry = await db.customSelect(
        'SELECT posted_snapshot_json FROM sales WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(sale.id)],
      ).getSingle();
      expect(
        snapshotAfterRetry.read<String>('posted_snapshot_json'),
        persistedSnapshot,
      );

      const supplierId = 'm01-w1-snapshot-backfill-supplier';
      await store.commerce.addOrUpdateSupplier(
        const Supplier(
          id: supplierId,
          name: 'M01 W1 Snapshot Backfill Supplier',
          phone: '',
          address: '',
          notes: '',
        ),
      );
      final purchase = await store.commerce.createPurchase(
        supplierId: supplierId,
        supplierName: 'M01 W1 Snapshot Backfill Supplier',
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        items: const <PurchaseItem>[
          PurchaseItem(
            productId: productId,
            productName: 'M01 W1 Snapshot Backfill Product',
            quantity: 2,
            unitCost: 5,
          ),
        ],
      );
      final purchaseWithExistingSnapshot = await store.commerce.createPurchase(
        supplierId: supplierId,
        supplierName: 'M01 W1 Snapshot Backfill Supplier',
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        items: const <PurchaseItem>[
          PurchaseItem(
            productId: productId,
            productName: 'M01 W1 Snapshot Backfill Product',
            quantity: 1,
            unitCost: 5,
          ),
        ],
      );
      final deletedPurchase = await store.commerce.createPurchase(
        supplierId: supplierId,
        supplierName: 'M01 W1 Snapshot Backfill Supplier',
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        items: const <PurchaseItem>[
          PurchaseItem(
            productId: productId,
            productName: 'M01 W1 Snapshot Backfill Product',
            quantity: 1,
            unitCost: 5,
          ),
        ],
      );
      final existingPurchaseSnapshotBefore = await db.customSelect(
        'SELECT posted_snapshot_json FROM purchases WHERE id = ?',
        variables: <Variable<Object>>[
          Variable<String>(purchaseWithExistingSnapshot.id),
        ],
      ).getSingle();
      final existingPurchaseSnapshot =
          existingPurchaseSnapshotBefore.read<String>('posted_snapshot_json');
      await db.customUpdate(
        'UPDATE purchases SET deleted_at = ?, posted_snapshot_json = ? '
        'WHERE id = ?',
        variables: <Variable<Object>>[
          const Variable<String>('2026-01-01T00:00:00.000Z'),
          const Variable<String>(''),
          Variable<String>(deletedPurchase.id),
        ],
      );
      await db.customUpdate(
        "UPDATE purchases SET posted_snapshot_json = '' WHERE id = ?",
        variables: <Variable<Object>>[Variable<String>(purchase.id)],
      );
      final purchaseBefore = await db.customSelect(
        'SELECT id, purchase_no, supplier_id, status, paid_amount, '
        'posted_snapshot_json FROM purchases WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(purchase.id)],
      ).getSingle();
      expect(purchaseBefore.read<String>('posted_snapshot_json'), isEmpty);

      final purchaseLoadStore = AppStore();
      addTearDown(purchaseLoadStore.dispose);
      await purchaseLoadStore.commerce.ensurePurchasesLoaded();
      final purchaseAfter = await db.customSelect(
        'SELECT id, purchase_no, supplier_id, status, paid_amount, '
        'posted_snapshot_json FROM purchases WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(purchase.id)],
      ).getSingle();
      final purchaseSnapshotJson = jsonDecode(
        purchaseAfter.read<String>('posted_snapshot_json'),
      ) as Map<String, dynamic>;
      final purchaseLines = purchaseSnapshotJson['lines'] as List<dynamic>;
      final purchaseLine = purchaseLines.single as Map<String, dynamic>;
      final purchaseTotals =
          purchaseSnapshotJson['totals'] as Map<String, dynamic>;
      final supplier = purchaseSnapshotJson['party'] as Map<String, dynamic>;
      expect(purchaseAfter.read<String>('id'), purchase.id);
      expect(purchaseAfter.read<String>('purchase_no'), purchase.purchaseNo);
      expect(purchaseAfter.read<String>('supplier_id'), supplierId);
      expect(purchaseAfter.read<String>('status'),
          purchaseBefore.read<String>('status'));
      expect(purchaseAfter.read<double>('paid_amount'), 0);
      expect(purchaseSnapshotJson['legacyBackfill'], isTrue);
      expect(purchaseSnapshotJson['documentType'], 'purchase_invoice');
      expect(purchaseSnapshotJson['documentId'], purchase.id);
      expect(purchaseSnapshotJson['documentNumber'], purchase.purchaseNo);
      expect(supplier['id'], supplierId);
      expect(supplier['name'], 'M01 W1 Snapshot Backfill Supplier');
      expect(purchaseLines, hasLength(1));
      expect(purchaseLine['productId'], productId);
      expect(purchaseLine['productName'], 'M01 W1 Snapshot Backfill Product');
      expect(purchaseLine['quantity'], 2);
      expect(purchaseLine['unitPrice'], 5);
      expect(purchaseLine['lineTotal'], 10);
      expect(purchaseTotals['subtotal'], 10);
      expect(purchaseTotals['grandTotal'], 10);
      final purchaseSkipRows = await db.customSelect(
        'SELECT id, deleted_at, posted_snapshot_json FROM purchases '
        'WHERE id IN (?, ?) ORDER BY id',
        variables: <Variable<Object>>[
          Variable<String>(purchaseWithExistingSnapshot.id),
          Variable<String>(deletedPurchase.id),
        ],
      ).get();
      expect(purchaseSkipRows, hasLength(2));
      final existingPurchaseAfter = purchaseSkipRows.singleWhere(
        (row) => row.read<String>('id') == purchaseWithExistingSnapshot.id,
      );
      final deletedPurchaseAfter = purchaseSkipRows.singleWhere(
        (row) => row.read<String>('id') == deletedPurchase.id,
      );
      expect(
        existingPurchaseAfter.read<String>('posted_snapshot_json'),
        existingPurchaseSnapshot,
      );
      expect(deletedPurchaseAfter.read<String>('deleted_at'), isNotEmpty);
      expect(deletedPurchaseAfter.read<String>('posted_snapshot_json'),
          isEmpty);

      final persistedPurchaseSnapshot =
          purchaseAfter.read<String>('posted_snapshot_json');
      final purchaseRetryStore = AppStore();
      addTearDown(purchaseRetryStore.dispose);
      await purchaseRetryStore.commerce.ensurePurchasesLoaded();
      final purchaseCountAfterRetry = await db.customSelect(
        'SELECT COUNT(*) AS row_count FROM purchases WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(purchase.id)],
      ).getSingle();
      expect(purchaseCountAfterRetry.read<int>('row_count'), 1);
      final purchaseSnapshotAfterRetry = await db.customSelect(
        'SELECT posted_snapshot_json FROM purchases WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(purchase.id)],
      ).getSingle();
      expect(
        purchaseSnapshotAfterRetry.read<String>('posted_snapshot_json'),
        persistedPurchaseSnapshot,
      );
    },
  );

  test(
    'posted document snapshots backfill after SQLite reopen',
    () async {
      const customerId = 'm01-w1-snapshot-restart-customer';
      const supplierId = 'm01-w1-snapshot-restart-supplier';
      const productId = 'm01-w1-snapshot-restart-product';
      await store.commerce.addOrUpdateCustomer(
        const Customer(
          id: customerId,
          name: 'M01 W1 Snapshot Restart Customer',
          phone: '',
          address: '',
        ),
      );
      await store.commerce.addOrUpdateSupplier(
        const Supplier(
          id: supplierId,
          name: 'M01 W1 Snapshot Restart Supplier',
          phone: '',
          address: '',
          notes: '',
        ),
      );
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: productId,
          code: 'M01-W1-SNAPSHOT-RESTART',
          name: 'M01 W1 Snapshot Restart Product',
          stock: 0,
          price: 11,
          cost: 4,
        ),
      );
      final sale = await store.commerce.createSale(
        customerId: customerId,
        customerName: 'M01 W1 Snapshot Restart Customer',
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        items: const <SaleItem>[
          SaleItem(
            productId: productId,
            productName: 'M01 W1 Snapshot Restart Product',
            quantity: 2,
            unitPrice: 11,
          ),
        ],
      );
      final purchase = await store.commerce.createPurchase(
        supplierId: supplierId,
        supplierName: 'M01 W1 Snapshot Restart Supplier',
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        items: const <PurchaseItem>[
          PurchaseItem(
            productId: productId,
            productName: 'M01 W1 Snapshot Restart Product',
            quantity: 3,
            unitCost: 4,
          ),
        ],
      );

      final originalDatabase = SqliteMigrationManager.database!;
      await originalDatabase.customUpdate(
        "UPDATE sales SET posted_snapshot_json = '' WHERE id = ?",
        variables: <Variable<Object>>[Variable<String>(sale.id)],
      );
      await originalDatabase.customUpdate(
        "UPDATE purchases SET posted_snapshot_json = '' WHERE id = ?",
        variables: <Variable<Object>>[Variable<String>(purchase.id)],
      );
      final beforeSales = await originalDatabase.customSelect(
        'SELECT id, posted_snapshot_json FROM sales WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(sale.id)],
      ).getSingle();
      final beforePurchases = await originalDatabase.customSelect(
        'SELECT id, posted_snapshot_json FROM purchases WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(purchase.id)],
      ).getSingle();
      expect(beforeSales.read<String>('id'), sale.id);
      expect(beforePurchases.read<String>('id'), purchase.id);
      expect(beforeSales.read<String>('posted_snapshot_json'), isEmpty);
      expect(beforePurchases.read<String>('posted_snapshot_json'), isEmpty);

      await support.shutdownPhase5SqliteStoreForTesting();
      final foundation =
          await SqliteMigrationManager.initializeFromExistingSqliteIfValidated();
      expect(foundation.sqliteFoundationReady, isTrue);
      final reopenedDatabase = SqliteMigrationManager.database!;
      expect(identical(reopenedDatabase, originalDatabase), isFalse);
      await LocalDatabaseService.useSqliteDatabaseForTesting(reopenedDatabase);
      await LocalDatabaseService.initialize();
      final reopened = AppStore();
      addTearDown(() async {
        await reopened.runtime.prepareForShutdown();
        reopened.dispose();
      });
      await reopened.runtime.initialize();
      await reopened.commerce.ensureSalesLoaded();
      await reopened.commerce.ensurePurchasesLoaded();

      final afterSales = await reopenedDatabase.customSelect(
        'SELECT id, posted_snapshot_json FROM sales WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(sale.id)],
      ).getSingle();
      final afterPurchases = await reopenedDatabase.customSelect(
        'SELECT id, posted_snapshot_json FROM purchases WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(purchase.id)],
      ).getSingle();
      final saleSnapshot = jsonDecode(
        afterSales.read<String>('posted_snapshot_json'),
      ) as Map<String, dynamic>;
      final purchaseSnapshot = jsonDecode(
        afterPurchases.read<String>('posted_snapshot_json'),
      ) as Map<String, dynamic>;
      expect(afterSales.read<String>('id'), sale.id);
      expect(saleSnapshot['documentId'], sale.id);
      expect(saleSnapshot['documentType'], 'sale');
      expect(saleSnapshot['legacyBackfill'], isTrue);
      expect(saleSnapshot['totals']['grandTotal'], 22);
      expect(afterPurchases.read<String>('id'), purchase.id);
      expect(purchaseSnapshot['documentId'], purchase.id);
      expect(purchaseSnapshot['documentType'], 'purchase_invoice');
      expect(purchaseSnapshot['legacyBackfill'], isTrue);
      expect(purchaseSnapshot['totals']['grandTotal'], 12);
      final saleCount = await reopenedDatabase.customSelect(
        'SELECT COUNT(*) AS row_count FROM sales WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(sale.id)],
      ).getSingle();
      final purchaseCount = await reopenedDatabase.customSelect(
        'SELECT COUNT(*) AS row_count FROM purchases WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(purchase.id)],
      ).getSingle();
      expect(saleCount.read<int>('row_count'), 1);
      expect(purchaseCount.read<int>('row_count'), 1);
    },
  );

  test(
    'overlapping sales and purchases loads persist one snapshot per document',
    () async {
      const customerId = 'm01-w1-snapshot-concurrent-customer';
      const supplierId = 'm01-w1-snapshot-concurrent-supplier';
      const productId = 'm01-w1-snapshot-concurrent-product';
      await store.commerce.addOrUpdateCustomer(
        const Customer(
          id: customerId,
          name: 'M01 W1 Snapshot Concurrent Customer',
          phone: '',
          address: '',
        ),
      );
      await store.commerce.addOrUpdateSupplier(
        const Supplier(
          id: supplierId,
          name: 'M01 W1 Snapshot Concurrent Supplier',
          phone: '',
          address: '',
          notes: '',
        ),
      );
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: productId,
          code: 'M01-W1-SNAPSHOT-CONCURRENT',
          name: 'M01 W1 Snapshot Concurrent Product',
          stock: 0,
          price: 17,
          cost: 6,
        ),
      );
      final sale = await store.commerce.createSale(
        customerId: customerId,
        customerName: 'M01 W1 Snapshot Concurrent Customer',
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        items: const <SaleItem>[
          SaleItem(
            productId: productId,
            productName: 'M01 W1 Snapshot Concurrent Product',
            quantity: 2,
            unitPrice: 17,
          ),
        ],
      );
      final purchase = await store.commerce.createPurchase(
        supplierId: supplierId,
        supplierName: 'M01 W1 Snapshot Concurrent Supplier',
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        items: const <PurchaseItem>[
          PurchaseItem(
            productId: productId,
            productName: 'M01 W1 Snapshot Concurrent Product',
            quantity: 3,
            unitCost: 6,
          ),
        ],
      );
      final db = SqliteMigrationManager.database!;
      await db.customUpdate(
        "UPDATE sales SET posted_snapshot_json = '' WHERE id = ?",
        variables: <Variable<Object>>[Variable<String>(sale.id)],
      );
      await db.customUpdate(
        "UPDATE purchases SET posted_snapshot_json = '' WHERE id = ?",
        variables: <Variable<Object>>[Variable<String>(purchase.id)],
      );

      final pageLoadStore = AppStore();
      addTearDown(pageLoadStore.dispose);
      await Future.wait<void>(<Future<void>>[
        pageLoadStore.commerce.ensureSalesLoaded(),
        pageLoadStore.commerce.ensurePurchasesLoaded(),
        pageLoadStore.runtime.ensureHeavyDataLoaded(failOnError: true),
      ]);

      final saleAfter = await db.customSelect(
        'SELECT id, posted_snapshot_json FROM sales WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(sale.id)],
      ).getSingle();
      final purchaseAfter = await db.customSelect(
        'SELECT id, posted_snapshot_json FROM purchases WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(purchase.id)],
      ).getSingle();
      final saleSnapshot = jsonDecode(
        saleAfter.read<String>('posted_snapshot_json'),
      ) as Map<String, dynamic>;
      final purchaseSnapshot = jsonDecode(
        purchaseAfter.read<String>('posted_snapshot_json'),
      ) as Map<String, dynamic>;
      final saleRows = await db.customSelect(
        'SELECT COUNT(*) AS row_count FROM sales WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(sale.id)],
      ).getSingle();
      final purchaseRows = await db.customSelect(
        'SELECT COUNT(*) AS row_count FROM purchases WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(purchase.id)],
      ).getSingle();

      expect(saleAfter.read<String>('id'), sale.id);
      expect(saleSnapshot['documentId'], sale.id);
      expect(saleSnapshot['documentType'], 'sale');
      expect(saleSnapshot['legacyBackfill'], isTrue);
      expect(saleSnapshot['totals']['grandTotal'], 34);
      expect(purchaseAfter.read<String>('id'), purchase.id);
      expect(purchaseSnapshot['documentId'], purchase.id);
      expect(purchaseSnapshot['documentType'], 'purchase_invoice');
      expect(purchaseSnapshot['legacyBackfill'], isTrue);
      expect(purchaseSnapshot['totals']['grandTotal'], 18);
      expect(saleRows.read<int>('row_count'), 1);
      expect(purchaseRows.read<int>('row_count'), 1);
    },
  );

  test(
    'heavy load backfills both sale and purchase documents across modules',
    () async {
      const customerId = 'm01-w1-snapshot-cross-module-customer';
      const supplierId = 'm01-w1-snapshot-cross-module-supplier';
      const productId = 'm01-w1-snapshot-cross-module-product';
      await store.commerce.addOrUpdateCustomer(
        const Customer(
          id: customerId,
          name: 'M01 W1 Snapshot Cross Module Customer',
          phone: '',
          address: '',
        ),
      );
      await store.commerce.addOrUpdateSupplier(
        const Supplier(
          id: supplierId,
          name: 'M01 W1 Snapshot Cross Module Supplier',
          phone: '',
          address: '',
          notes: '',
        ),
      );
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: productId,
          code: 'M01-W1-SNAPSHOT-CROSS-MODULE',
          name: 'M01 W1 Snapshot Cross Module Product',
          stock: 0,
          price: 12,
          cost: 5,
        ),
      );
      final sale = await store.commerce.createSale(
        customerId: customerId,
        customerName: 'M01 W1 Snapshot Cross Module Customer',
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        items: const <SaleItem>[
          SaleItem(
            productId: productId,
            productName: 'M01 W1 Snapshot Cross Module Product',
            quantity: 2,
            unitPrice: 12,
          ),
        ],
      );
      final purchase = await store.commerce.createPurchase(
        supplierId: supplierId,
        supplierName: 'M01 W1 Snapshot Cross Module Supplier',
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        items: const <PurchaseItem>[
          PurchaseItem(
            productId: productId,
            productName: 'M01 W1 Snapshot Cross Module Product',
            quantity: 3,
            unitCost: 5,
          ),
        ],
      );
      final db = SqliteMigrationManager.database!;
      await db.customUpdate(
        "UPDATE sales SET posted_snapshot_json = '' WHERE id = ?",
        variables: <Variable<Object>>[Variable<String>(sale.id)],
      );
      await db.customUpdate(
        "UPDATE purchases SET posted_snapshot_json = '' WHERE id = ?",
        variables: <Variable<Object>>[Variable<String>(purchase.id)],
      );

      final heavyLoadStore = AppStore();
      addTearDown(heavyLoadStore.dispose);
      await heavyLoadStore.runtime.ensureHeavyDataLoaded(failOnError: true);

      final saleAfter = await db.customSelect(
        'SELECT posted_snapshot_json FROM sales WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(sale.id)],
      ).getSingle();
      final purchaseAfter = await db.customSelect(
        'SELECT posted_snapshot_json FROM purchases WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(purchase.id)],
      ).getSingle();
      final saleSnapshot = jsonDecode(
        saleAfter.read<String>('posted_snapshot_json'),
      ) as Map<String, dynamic>;
      final purchaseSnapshot = jsonDecode(
        purchaseAfter.read<String>('posted_snapshot_json'),
      ) as Map<String, dynamic>;

      expect(saleSnapshot['documentId'], sale.id);
      expect(saleSnapshot['documentType'], 'sale');
      expect(saleSnapshot['party']['id'], customerId);
      expect(saleSnapshot['lines'].single['productId'], productId);
      expect(saleSnapshot['totals']['grandTotal'], 24);
      expect(purchaseSnapshot['documentId'], purchase.id);
      expect(purchaseSnapshot['documentType'], 'purchase_invoice');
      expect(purchaseSnapshot['party']['id'], supplierId);
      expect(purchaseSnapshot['lines'].single['productId'], productId);
      expect(purchaseSnapshot['totals']['grandTotal'], 15);
    },
  );

  test(
    'AUX-068.failure_atomicity failed snapshot backfill rolls back SQLite but leaves the first model changed',
    () async {
      const customerId = 'm01-w1-snapshot-failure-customer';
      const productId = 'm01-w1-snapshot-failure-product';
      await store.commerce.addOrUpdateCustomer(
        const Customer(
          id: customerId,
          name: 'M01 W1 Snapshot Failure Customer',
          phone: '',
          address: '',
        ),
      );
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: productId,
          code: 'M01-W1-SNAPSHOT-FAILURE',
          name: 'M01 W1 Snapshot Failure Product',
          stock: 0,
          price: 9,
          cost: 3,
        ),
      );
      Future<Sale> createSale() => store.commerce.createSale(
            customerId: customerId,
            customerName: 'M01 W1 Snapshot Failure Customer',
            paymentMethod: 'Credit',
            paymentStatus: 'credit',
            items: <SaleItem>[
              SaleItem(
                productId: productId,
                productName: 'M01 W1 Snapshot Failure Product',
                quantity: 1,
                unitPrice: 9,
              ),
            ],
          );
      final first = await createSale();
      final second = await createSale();
      final db = SqliteMigrationManager.database!;
      for (final sale in <Sale>[first, second]) {
        await db.customUpdate(
          "UPDATE sales SET posted_snapshot_json = '' WHERE id = ?",
          variables: <Variable<Object>>[Variable<String>(sale.id)],
        );
      }
      await db.customStatement('''
        CREATE TRIGGER m01_w1_reject_second_snapshot
        BEFORE UPDATE OF posted_snapshot_json ON sales
        WHEN OLD.id = '${second.id}'
        BEGIN
          SELECT RAISE(ABORT, 'M01 W1 injected second snapshot failure');
        END
        ''');
      addTearDown(() => db.customStatement(
          'DROP TRIGGER IF EXISTS m01_w1_reject_second_snapshot'));

      final pageLoadStore = AppStore();
      addTearDown(pageLoadStore.dispose);
      await expectLater(
        pageLoadStore.commerce.ensureSalesLoaded(),
        throwsA(anything),
      );

      final persisted = await db.customSelect(
        'SELECT id, posted_snapshot_json FROM sales WHERE id IN (?, ?) '
        'ORDER BY id',
        variables: <Variable<Object>>[
          Variable<String>(first.id),
          Variable<String>(second.id),
        ],
      ).get();
      final loaded = pageLoadStore.commerce.sales
          .where((sale) => sale.id == first.id || sale.id == second.id)
          .toList(growable: false);
      final loadedFirst = loaded.singleWhere((sale) => sale.id == first.id);
      final loadedSecond = loaded.singleWhere((sale) => sale.id == second.id);
      expect(persisted, hasLength(2));
      expect(
        persisted.every((row) => row.read<String>('posted_snapshot_json').isEmpty),
        isTrue,
      );
      expect(loaded, hasLength(2));
      expect(loadedFirst.postedSnapshot, isNotNull);
      expect(loadedFirst.postedSnapshot!.documentId, first.id);
      expect(loadedFirst.postedSnapshot!.legacyBackfill, isTrue);
      expect(loadedFirst.postedSnapshot!.totals.grandTotal, 9);
      expect(loadedSecond.postedSnapshot, isNull);
    },
  );

  testWidgets(
    'AUX-068.permissions sales snapshot backfill does not run for an actor denied sales access',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      const customerId = 'm01-w1-snapshot-denied-customer';
      const productId = 'm01-w1-snapshot-denied-product';
      await store.commerce.addOrUpdateCustomer(
        const Customer(
          id: customerId,
          name: 'M01 W1 Snapshot Denied Customer',
          phone: '',
          address: '',
        ),
      );
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: productId,
          code: 'M01-W1-SNAPSHOT-DENIED',
          name: 'M01 W1 Snapshot Denied Product',
          stock: 0,
          price: 8,
          cost: 2,
        ),
      );
      final sale = await store.commerce.createSale(
        customerId: customerId,
        customerName: 'M01 W1 Snapshot Denied Customer',
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        items: const <SaleItem>[
          SaleItem(
            productId: productId,
            productName: 'M01 W1 Snapshot Denied Product',
            quantity: 1,
            unitPrice: 8,
          ),
        ],
      );
      final db = SqliteMigrationManager.database!;
      await db.customUpdate(
        "UPDATE sales SET posted_snapshot_json = '' WHERE id = ?",
        variables: <Variable<Object>>[Variable<String>(sale.id)],
      );
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm01-w1-snapshot-denied-user',
          fullName: 'M01 W1 Snapshot Denied User',
          username: 'm01-w1-snapshot-denied-user',
          passwordHash: '',
          roleId: 'm01-w1-snapshot-denied-role',
        ),
        currentRole: 'M01 W1 Snapshot Denied Role',
        permissions: <AppPermission>{},
        rememberLogin: false,
      );

      await tester.pumpWidget(MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const [Locale('en'), Locale('ar')],
        home: Scaffold(body: SalesPage(store: store)),
      ));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(SalesPage)));
      final persisted = await db.customSelect(
        'SELECT posted_snapshot_json FROM sales WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(sale.id)],
      ).getSingle();

      expect(store.security.canViewSales, isFalse);
      expect(find.text(tr.text('no_access_sales_data')), findsOneWidget);
      expect(persisted.read<String>('posted_snapshot_json'), isEmpty);
    },
  );

  testWidgets(
    'AUX-068.permissions read-only sales access permits load-time snapshot backfill',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      const customerId = 'm01-w1-snapshot-viewer-customer';
      const productId = 'm01-w1-snapshot-viewer-product';
      await store.commerce.addOrUpdateCustomer(
        const Customer(
          id: customerId,
          name: 'M01 W1 Snapshot Viewer Customer',
          phone: '',
          address: '',
        ),
      );
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: productId,
          code: 'M01-W1-SNAPSHOT-VIEWER',
          name: 'M01 W1 Snapshot Viewer Product',
          stock: 0,
          price: 8,
          cost: 2,
        ),
      );
      final sale = await store.commerce.createSale(
        customerId: customerId,
        customerName: 'M01 W1 Snapshot Viewer Customer',
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        items: const <SaleItem>[
          SaleItem(
            productId: productId,
            productName: 'M01 W1 Snapshot Viewer Product',
            quantity: 1,
            unitPrice: 8,
          ),
        ],
      );
      final db = SqliteMigrationManager.database!;
      await db.customUpdate(
        "UPDATE sales SET posted_snapshot_json = '' WHERE id = ?",
        variables: <Variable<Object>>[Variable<String>(sale.id)],
      );
      const viewerId = 'm01-w1-snapshot-viewer';
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: viewerId,
          fullName: 'M01 W1 Snapshot Viewer',
          username: viewerId,
          passwordHash: '',
          roleId: 'm01-w1-snapshot-viewer-role',
          extraPermissions: <String>{AppPermission.salesView},
        ),
        currentRole: 'M01 W1 Snapshot Viewer',
        permissions: const <String>{AppPermission.salesView},
        rememberLogin: false,
      );

      await tester.pumpWidget(MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const [Locale('en'), Locale('ar')],
        home: Scaffold(body: SalesPage(store: store)),
      ));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await store.commerce.ensureSalesPageDataLoaded();

      final persisted = await db.customSelect(
        'SELECT posted_snapshot_json FROM sales WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(sale.id)],
      ).getSingle();
      final snapshot = jsonDecode(
        persisted.read<String>('posted_snapshot_json'),
      ) as Map<String, dynamic>;
      expect(store.security.canViewSales, isTrue);
      expect(store.security.hasPermission(AppPermission.salesCreate), isFalse);
      expect(find.text(AppLocalizations.of(
        tester.element(find.byType(SalesPage)),
      ).text('no_access_sales_data')), findsNothing);
      expect(snapshot['documentId'], sale.id);
      expect(snapshot['legacyBackfill'], isTrue);
      expect((snapshot['totals'] as Map)['grandTotal'], 8);
    },
  );

  testWidgets(
    'AUX-068.permissions read-only purchase access permits load-time snapshot backfill',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      const supplierId = 'm01-w1-purchase-snapshot-viewer-supplier';
      const productId = 'm01-w1-purchase-snapshot-viewer-product';
      await store.commerce.addOrUpdateSupplier(
        const Supplier(
          id: supplierId,
          name: 'M01 W1 Purchase Snapshot Viewer Supplier',
          phone: '',
          address: '',
          notes: '',
        ),
      );
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: productId,
          code: 'M01-W1-PURCHASE-SNAPSHOT-VIEWER',
          name: 'M01 W1 Purchase Snapshot Viewer Product',
          stock: 0,
          price: 8,
          cost: 3,
        ),
      );
      final purchase = await store.commerce.createPurchase(
        supplierId: supplierId,
        supplierName: 'M01 W1 Purchase Snapshot Viewer Supplier',
        receiveNow: true,
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        items: const <PurchaseItem>[
          PurchaseItem(
            productId: productId,
            productName: 'M01 W1 Purchase Snapshot Viewer Product',
            quantity: 1,
            unitCost: 8,
          ),
        ],
      );
      final db = SqliteMigrationManager.database!;
      await db.customUpdate(
        "UPDATE purchases SET posted_snapshot_json = '' WHERE id = ?",
        variables: <Variable<Object>>[Variable<String>(purchase.id)],
      );
      const viewerId = 'm01-w1-purchase-snapshot-viewer';
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: viewerId,
          fullName: 'M01 W1 Purchase Snapshot Viewer',
          username: viewerId,
          passwordHash: '',
          roleId: 'm01-w1-purchase-snapshot-viewer-role',
          extraPermissions: <String>{AppPermission.purchasesView},
        ),
        currentRole: 'M01 W1 Purchase Snapshot Viewer',
        permissions: const <String>{AppPermission.purchasesView},
        rememberLogin: false,
      );

      await tester.pumpWidget(MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const [Locale('en'), Locale('ar')],
        home: Scaffold(body: PurchasesPage(store: store)),
      ));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await store.commerce.ensurePurchasesLoaded();

      final persisted = await db.customSelect(
        'SELECT posted_snapshot_json FROM purchases WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(purchase.id)],
      ).getSingle();
      final snapshot = jsonDecode(
        persisted.read<String>('posted_snapshot_json'),
      ) as Map<String, dynamic>;
      expect(store.security.canViewPurchases, isTrue);
      expect(store.security.canManagePurchases, isFalse);
      expect(snapshot['documentId'], purchase.id);
      expect(snapshot['documentType'], 'purchase_invoice');
      expect(snapshot['legacyBackfill'], isTrue);
      expect((snapshot['totals'] as Map)['grandTotal'], 8);
    },
  );
}
