import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/catalog_item.dart';
import 'package:ventio/models/purchase_item.dart';
import 'package:ventio/models/supplier.dart';
import 'package:ventio/models/supplier_product_price.dart';

import 'helpers/products_page_source.dart';
import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  group('Product catalog and supplier pricing behavior', () {
    late AppStore store;

    setUp(() async {
      store = await support.readyPhase5SqliteStore();
    });

    tearDown(() async {
      await support.shutdownPhase5SqliteStoreForTesting();
    });

    test(
      'AUD-T01C-M02-W3-PRD-008-I-01 catalog names reject blank and normalized brand duplicates',
      () async {
        final category =
            CatalogItem(id: 'cat-old', nameEn: 'Audit Category', nameAr: '');
        final brand =
            CatalogItem(id: 'brand-old', nameEn: 'Audit Brand', nameAr: '');
        final unit =
            CatalogItem(id: 'unit-old', nameEn: 'Audit Unit', nameAr: '');
        await store.catalog.addOrUpdateCategory(category);
        await store.catalog.addOrUpdateBrand(brand);
        await store.catalog.addOrUpdateUnit(unit);

        final product = support
            .phase5Product(
              id: 'catalog-linked-product',
              code: 'CAT-LINKED',
              stock: 0,
            )
            .copyWith(
              category: category.nameEn,
              brand: brand.nameEn,
              unit: unit.nameEn,
            );
        await store.catalog.addOrUpdateProduct(product);

        await store.catalog.addOrUpdateCategory(
          category.copyWith(nameEn: 'Audit Category Updated'),
        );
        await store.catalog.addOrUpdateBrand(
          brand.copyWith(nameEn: 'Audit Brand Updated'),
        );
        await store.catalog.addOrUpdateUnit(
          unit.copyWith(nameEn: 'Audit Unit Updated'),
        );

        final updated = store.catalog.productById(product.id)!;
        expect(updated.category, 'Audit Category Updated');
        expect(updated.brand, 'Audit Brand Updated');
        expect(updated.unit, 'Audit Unit Updated');
        // AUD-T01C-M02-W2-PRD-007-CROSS: brand rename reaches the durable
        // product owner and both domain events retain the propagated value.
        final persistedProduct = await SqliteMigrationManager.database!.customSelect(
          "SELECT brand FROM products WHERE id = ? AND deleted_at = ''",
          variables: <Variable<Object>>[Variable<String>(product.id)],
        ).getSingle();
        expect(persistedProduct.data['brand'], 'Audit Brand Updated');
        final brandAndProductEvents = await SqliteMigrationManager.database!.customSelect(
          "SELECT entity_type, entity_id, operation, payload_json "
          "FROM sync_events WHERE operation = 'update' "
          "AND ((entity_type = 'brand' AND entity_id = ?) "
          "OR (entity_type = 'product' AND entity_id = ?))",
          variables: <Variable<Object>>[
            Variable<String>(brand.id),
            Variable<String>(product.id),
          ],
        ).get();
        final brandEvent = brandAndProductEvents.singleWhere(
          (row) => row.data['entity_type'] == 'brand',
        );
        final productEvent = brandAndProductEvents.singleWhere(
          (row) => row.data['entity_type'] == 'product',
        );
        expect(brandEvent.data['operation'], 'update');
        expect(productEvent.data['operation'], 'update');
        expect(
          (jsonDecode(productEvent.data['payload_json'] as String)
              as Map<String, dynamic>)['brand'],
          'Audit Brand Updated',
        );
        expect(
          store.catalog.categories
              .singleWhere((item) => item.id == category.id)
              .nameEn,
          'Audit Category Updated',
        );

        await expectLater(
          store.catalog.addOrUpdateCategory(
            CatalogItem(
              id: 'cat-duplicate',
              nameEn: ' audit category updated ',
              nameAr: '',
            ),
          ),
          throwsArgumentError,
        );
        await expectLater(
          store.catalog.addOrUpdateBrand(
            CatalogItem(id: 'brand-empty', nameEn: ' ', nameAr: ''),
          ),
          throwsArgumentError,
        );
        await expectLater(
          store.catalog.addOrUpdateBrand(
            CatalogItem(
              id: 'brand-normalized-duplicate',
              nameEn: ' audit brand updated ',
              nameAr: '',
            ),
          ),
          throwsArgumentError,
        );
        expect(
          store.catalog.brands.any(
            (item) => item.id == 'brand-normalized-duplicate',
          ),
          isFalse,
        );
        final rejectedBrandRow = await SqliteMigrationManager.database!
            .customSelect(
          'SELECT COUNT(*) AS n FROM catalog_brands WHERE id = ?',
          variables: const <Variable<Object>>[
            Variable<String>('brand-normalized-duplicate'),
          ],
        ).getSingle();
        expect(rejectedBrandRow.read<int>('n'), 0);
      },
    );

    test(
      'used categories and units require a valid replacement before deletion',
      () async {
        // AUD-T01C-M02-W2-PRD-009-INVALID: reject missing, self, and unknown
        // replacement targets without changing the product reference.
        final category =
            CatalogItem(id: 'cat-replace-old', nameEn: 'Old Category', nameAr: '');
        final categoryReplacement = CatalogItem(
          id: 'cat-replace-new',
          nameEn: 'Replacement Category',
          nameAr: '',
        );
        final unit =
            CatalogItem(id: 'unit-replace-old', nameEn: 'Old Unit', nameAr: '');
        final unitReplacement = CatalogItem(
          id: 'unit-replace-new',
          nameEn: 'Replacement Unit',
          nameAr: '',
        );
        await store.catalog.addOrUpdateCategory(category);
        await store.catalog.addOrUpdateCategory(categoryReplacement);
        await store.catalog.addOrUpdateUnit(unit);
        await store.catalog.addOrUpdateUnit(unitReplacement);
        final product = support
            .phase5Product(
              id: 'catalog-replacement-product',
              code: 'CAT-REPLACE',
              stock: 0,
            )
            .copyWith(category: category.nameEn, unit: unit.nameEn);
        await store.catalog.addOrUpdateProduct(product);

        expect(store.catalog.productsUsingCatalogItem('category', category), 1);
        await expectLater(
          store.catalog.replaceAndDeleteCatalogItem(
            type: 'category',
            item: category,
          ),
          throwsStateError,
        );
        expect(
          store.catalog.productById(product.id)!.category,
          category.nameEn,
        );
        await expectLater(
          store.catalog.replaceAndDeleteCatalogItem(
            type: 'category',
            item: category,
            replacement: category,
          ),
          throwsStateError,
        );
        await expectLater(
          store.catalog.replaceAndDeleteCatalogItem(
            type: 'category',
            item: category,
            replacement: CatalogItem(
              id: 'cat-no-longer-active',
              nameEn: 'Inactive Replacement',
              nameAr: '',
            ),
          ),
          throwsStateError,
        );
        expect(
          store.catalog.productById(product.id)!.category,
          category.nameEn,
        );

        await store.catalog.replaceAndDeleteCatalogItem(
          type: 'category',
          item: category,
          replacement: categoryReplacement,
        );
        await store.catalog.replaceAndDeleteCatalogItem(
          type: 'unit',
          item: unit,
          replacement: unitReplacement,
        );

        final updated = store.catalog.productById(product.id)!;
        expect(updated.category, categoryReplacement.nameEn);
        expect(updated.unit, unitReplacement.nameEn);
        expect(
          store.catalog.categories
              .where((item) => !item.isDeleted)
              .map((item) => item.id),
          isNot(contains(category.id)),
        );
        expect(
          store.catalog.units
              .where((item) => !item.isDeleted)
              .map((item) => item.id),
          isNot(contains(unit.id)),
        );
      },
    );

    test(
      'AUD-T01C-M02-W3-PRD-012-R-01 repeating a completed catalog replacement delete is a durable no-op',
      () async {
        final category = CatalogItem(
          id: 'm02-w3-prd012-retry-old',
          nameEn: 'M02 W3 retry old category',
          nameAr: '',
        );
        final replacement = CatalogItem(
          id: 'm02-w3-prd012-retry-new',
          nameEn: 'M02 W3 retry replacement category',
          nameAr: '',
        );
        await store.catalog.addOrUpdateCategory(category);
        await store.catalog.addOrUpdateCategory(replacement);
        final product = support.phase5Product(
          id: 'm02-w3-prd012-retry-product',
          code: 'M02-W3-PRD012-RETRY',
          stock: 0,
        ).copyWith(category: category.nameEn);
        await store.catalog.addOrUpdateProduct(product);

        await store.catalog.replaceAndDeleteCatalogItem(
          type: 'category',
          item: category,
          replacement: replacement,
        );
        final deleteChangesBeforeRetry = store.sync.changes
            .where((change) =>
                change.entityType == 'category' &&
                change.entityId == category.id &&
                change.operation == 'delete')
            .length;
        final productChangesBeforeRetry = store.sync.changes
            .where((change) =>
                change.entityType == 'product' &&
                change.entityId == product.id &&
                change.operation == 'update')
            .length;
        expect(deleteChangesBeforeRetry, 1);
        expect(productChangesBeforeRetry, 1);
        final deleteEventsBeforeRetry = await SqliteMigrationManager.database!
            .customSelect(
          "SELECT COUNT(*) AS n FROM pending_sync_changes "
          "WHERE entity_type = 'category' AND entity_id = ? AND operation = 'delete'",
          variables: <Variable<Object>>[Variable<String>(category.id)],
        ).getSingle();
        final productEventsBeforeRetry = await SqliteMigrationManager.database!
            .customSelect(
          "SELECT COUNT(*) AS n FROM pending_sync_changes "
          "WHERE entity_type = 'product' AND entity_id = ? AND operation = 'update'",
          variables: <Variable<Object>>[Variable<String>(product.id)],
        ).getSingle();
        expect(deleteEventsBeforeRetry.read<int>('n'), 1);
        expect(productEventsBeforeRetry.read<int>('n'), 1);

        await store.catalog.replaceAndDeleteCatalogItem(
          type: 'category',
          item: category,
          replacement: replacement,
        );

        final durableCategory = await SqliteMigrationManager.database!
            .customSelect(
          'SELECT id, deleted_at FROM catalog_categories WHERE id = ?',
          variables: <Variable<Object>>[Variable<String>(category.id)],
        ).getSingle();
        final durableProduct = await SqliteMigrationManager.database!
            .customSelect(
          'SELECT id, category FROM products WHERE id = ?',
          variables: <Variable<Object>>[Variable<String>(product.id)],
        ).getSingle();
        expect(durableCategory.read<String>('id'), category.id);
        expect(durableCategory.read<String>('deleted_at'), isNotEmpty);
        expect(durableProduct.read<String>('category'), replacement.nameEn);
        final deleteEventsAfterRetry = await SqliteMigrationManager.database!
            .customSelect(
          "SELECT COUNT(*) AS n FROM pending_sync_changes "
          "WHERE entity_type = 'category' AND entity_id = ? AND operation = 'delete'",
          variables: <Variable<Object>>[Variable<String>(category.id)],
        ).getSingle();
        final productEventsAfterRetry = await SqliteMigrationManager.database!
            .customSelect(
          "SELECT COUNT(*) AS n FROM pending_sync_changes "
          "WHERE entity_type = 'product' AND entity_id = ? AND operation = 'update'",
          variables: <Variable<Object>>[Variable<String>(product.id)],
        ).getSingle();
        expect(deleteEventsAfterRetry.read<int>('n'), 1);
        expect(productEventsAfterRetry.read<int>('n'), 1);
        expect(
          store.sync.changes
              .where((change) =>
                  change.entityType == 'category' &&
                  change.entityId == category.id &&
                  change.operation == 'delete')
              .length,
          deleteChangesBeforeRetry,
        );
        expect(
          store.sync.changes
              .where((change) =>
                  change.entityType == 'product' &&
                  change.entityId == product.id &&
                  change.operation == 'update')
              .length,
          productChangesBeforeRetry,
        );
      },
    );

    test(
      'brand replace and delete is rejected because the manager exposes no delete action',
      () async {
        // AUD-T01C-M02-W2-PRD-009-INVALID: unsupported catalog types are rejected.
        final brand =
            CatalogItem(id: 'brand-no-delete', nameEn: 'Brand No Delete', nameAr: '');
        await store.catalog.addOrUpdateBrand(brand);

        await expectLater(
          store.catalog.replaceAndDeleteCatalogItem(
            type: 'brand',
            item: brand,
          ),
          throwsArgumentError,
        );

        final source = readProductsPageImplementationSource();
        expect(
          source,
          contains("widget.type == 'category' || widget.type == 'unit'"),
        );
        expect(source, contains('if (!_supportsDelete) return;'));
        expect(source, contains('replaceAndDeleteCatalogItem('));
      },
    );

    test(
      'product cost snapshot reads warehouse quantity and unit cost from SQLite batches',
      () async {
        final product = support.phase5Product(
          id: 'snapshot-product',
          code: 'SNAPSHOT',
          stock: 0,
          cost: 7,
        );
        await store.catalog.addOrUpdateProduct(product);
        final stockedWarehouse =
            await store.inventory.createWarehouse(name: 'Snapshot Stocked');
        final emptyWarehouse =
            await store.inventory.createWarehouse(name: 'Snapshot Empty');
        await store.inventory.adjustStock(
          productId: product.id,
          warehouseId: stockedWarehouse.id,
          quantityDelta: 4,
          reason: 'seed cost snapshot',
        );
        await store.catalog.addOrUpdateProduct(product.copyWith(cost: 13));
        await store.inventory.adjustStock(
          productId: product.id,
          warehouseId: stockedWarehouse.id,
          quantityDelta: 2,
          reason: 'second cost layer',
        );

        // AUD-T01C-M02-W2-PRD-019-PHYSICAL/CALCULATION: derive expected
        // quantity and carrying value from independent SQLite source rows.
        final sourceBatchRows = await SqliteMigrationManager.database!
            .customSelect(
          'SELECT SUM(bb.quantity) AS quantity, '
          'SUM(bb.quantity * b.unit_cost) AS carrying_value, '
          'COUNT(DISTINCT b.id) AS batch_count FROM inventory_batch_balances bb '
          'JOIN inventory_batches b ON b.id = bb.batch_id '
          'AND b.store_id = bb.store_id AND b.product_id = bb.product_id '
          'WHERE bb.store_id = ? AND bb.product_id = ? '
          'AND bb.warehouse_id = ? AND bb.quantity > 0.000001 '
          "AND b.source_type <> 'inventory_deficit'",
          variables: <Variable<Object>>[
            Variable<String>(store.runtime.identity.storeId),
            Variable<String>(product.id),
            Variable<String>(stockedWarehouse.id),
          ],
        ).getSingle();
        final sourceQuantity = (sourceBatchRows.data['quantity'] as num)
            .toDouble();
        final sourceCarryingValue =
            (sourceBatchRows.data['carrying_value'] as num).toDouble();
        final sourceBatchCount =
            (sourceBatchRows.data['batch_count'] as num).toInt();
        expect(sourceQuantity, 6);
        expect(sourceCarryingValue, closeTo(54, 0.000001));
        expect(sourceBatchCount, 2);
        final sourceCarryingUnitCost = sourceCarryingValue / sourceQuantity;
        expect(sourceCarryingUnitCost, closeTo(9, 0.000001));
        final sourceCostLayers = await SqliteMigrationManager.database!
            .customSelect(
          'SELECT b.unit_cost, bb.quantity FROM inventory_batch_balances bb '
          'JOIN inventory_batches b ON b.id = bb.batch_id '
          'WHERE bb.store_id = ? AND bb.product_id = ? '
          'AND bb.warehouse_id = ? AND bb.quantity > 0.000001 '
          "AND b.source_type <> 'inventory_deficit' ORDER BY b.unit_cost",
          variables: <Variable<Object>>[
            Variable<String>(store.runtime.identity.storeId),
            Variable<String>(product.id),
            Variable<String>(stockedWarehouse.id),
          ],
        ).get();
        expect(sourceCostLayers, hasLength(2));
        expect(sourceCostLayers[0].read<double>('unit_cost'), 7);
        expect(sourceCostLayers[0].read<double>('quantity'), 4);
        expect(sourceCostLayers[1].read<double>('unit_cost'), 13);
        expect(sourceCostLayers[1].read<double>('quantity'), 2);

        final stockedSnapshot =
            await store.catalog.productCostSnapshotForProduct(
          product,
          warehouseId: stockedWarehouse.id,
        );
        expect(stockedSnapshot.productId, product.id);
        expect(stockedSnapshot.warehouseId, stockedWarehouse.id);
        expect(stockedSnapshot.inventoryQuantity, sourceQuantity);
        expect(
          stockedSnapshot.currentInventoryUnitCost,
          closeTo(sourceCarryingUnitCost, 0.000001),
        );
        expect(stockedSnapshot.batchCount, sourceBatchCount);
        expect(stockedSnapshot.referenceUnitCost, closeTo(13, 0.000001));
        expect(stockedSnapshot.hasInventory, isTrue);

        final emptySnapshot =
            await store.catalog.productCostSnapshotForProduct(
          product,
          warehouseId: emptyWarehouse.id,
        );
        expect(emptySnapshot.inventoryQuantity, 0);
        expect(emptySnapshot.currentInventoryUnitCost, 0);
        expect(emptySnapshot.hasInventory, isFalse);
      },
    );

    test(
      'AUD-T01C-W10-PRD-021-IO-01 supplier price deletion is durable and leaves another supplier active',
      () async {
        final product = support.phase5Product(
          id: 'supplier-price-product',
          code: 'SUP-PRICE',
          stock: 0,
        );
        await store.catalog.addOrUpdateProduct(product);
        await store.commerce.addOrUpdateSupplier(
          Supplier(
            id: 'supplier-a',
            name: 'Supplier A',
            phone: '',
            address: '',
            notes: '',
          ),
        );
        await store.commerce.addOrUpdateSupplier(
          Supplier(
            id: 'supplier-b',
            name: 'Supplier B',
            phone: '',
            address: '',
            notes: '',
          ),
        );

        final preferred = SupplierProductPrice(
          id: 'supplier-price-a',
          productId: product.id,
          supplierId: 'supplier-a',
          cost: 2,
          isPreferred: true,
        );
        final other = SupplierProductPrice(
          id: 'supplier-price-b',
          productId: product.id,
          supplierId: 'supplier-b',
          cost: 3,
        );
        await store.commerce.addOrUpdateSupplierProductPrice(preferred);
        await store.commerce.addOrUpdateSupplierProductPrice(other);
        // AUD-T01C-M02-W2-PRD-020-NORMAL: verify successful public-owner
        // supplier-price writes directly in their typed SQLite row.
        final persistedInitialPrice = await SqliteMigrationManager.database!
            .customSelect(
          '''SELECT product_id, supplier_id, cost, version
             FROM supplier_product_prices WHERE id = ? AND deleted_at = '' ''',
          variables: const <Variable<Object>>[
            Variable<String>('supplier-price-a'),
          ],
        ).getSingle();
        expect(persistedInitialPrice.read<String>('product_id'), product.id);
        expect(persistedInitialPrice.read<String>('supplier_id'), 'supplier-a');
        expect(persistedInitialPrice.read<double>('cost'), 2);
        expect(persistedInitialPrice.read<int>('version'), 1);

        await store.commerce.addOrUpdateSupplierProductPrice(
          preferred.copyWith(
            cost: 2.5,
            currency: 'lbp',
            supplierSku: ' SKU-42 ',
          ),
        );
        final firstUpdate = store.commerce.supplierProductPriceFor(
          productId: product.id,
          supplierId: 'supplier-a',
        )!;
        expect(firstUpdate.id, preferred.id);
        expect(firstUpdate.cost, 2.5);
        expect(firstUpdate.currency, 'LBP');
        expect(firstUpdate.supplierSku, 'SKU-42');
        expect(firstUpdate.version, 2);
        expect(firstUpdate.priceHistory, hasLength(1));
        expect(firstUpdate.priceHistory.single.oldCost, 2);
        expect(firstUpdate.priceHistory.single.newCost, 2.5);
        expect(firstUpdate.priceHistory.single.currency, 'LBP');

        await store.commerce.addOrUpdateSupplierProductPrice(
          firstUpdate.copyWith(cost: 3, isPreferred: true),
        );
        final secondUpdate = store.commerce.supplierProductPriceFor(
          productId: product.id,
          supplierId: 'supplier-a',
        )!;
        final supplierB =
            store.commerce.supplierProductPriceFor(
              productId: product.id,
              supplierId: 'supplier-b',
            )!;
        expect(secondUpdate.id, preferred.id);
        expect(secondUpdate.version, 3);
        expect(secondUpdate.priceHistory, hasLength(2));
        expect(secondUpdate.priceHistory.last.oldCost, 2.5);
        expect(secondUpdate.priceHistory.last.newCost, 3);
        expect(secondUpdate.isPreferred, isTrue);
        expect(supplierB.isPreferred, isFalse);

        await store.commerce.deleteSupplierProductPrice(other.id);
        expect(
          store.commerce.supplierProductPricesForProduct(product.id)
              .map((item) => item.id),
          [preferred.id],
        );
        expect(
          store.commerce.supplierProductPriceFor(
            productId: product.id,
            supplierId: 'supplier-b',
          ),
          isNull,
        );
        final persistedPrices = await SqliteMigrationManager.database!
            .customSelect(
          'SELECT id, deleted_at, sync_status FROM supplier_product_prices '
          'WHERE id IN (?, ?) ORDER BY id',
          variables: <Variable<Object>>[
            Variable<String>(preferred.id),
            Variable<String>(other.id),
          ],
        ).get();
        expect(persistedPrices, hasLength(2));
        final persistedById = <String, Map<String, dynamic>>{
          for (final row in persistedPrices)
            row.read<String>('id'): row.data,
        };
        expect(persistedById[other.id]!['deleted_at'], isNotEmpty);
        expect(persistedById[other.id]!['sync_status'], 'pending');
        expect(persistedById[preferred.id]!['deleted_at'], isEmpty);
      },
    );

    test(
      'supplier product price rejects missing references and negative costs',
      () async {
        // AUD-T01C-M02-W2-PRD-020-INVALID: rejected inputs leave no price row.
        final db = SqliteMigrationManager.database!;
        final eventsBefore = await db.customSelect(
          "SELECT COUNT(*) AS n FROM sync_events "
          "WHERE entity_type = 'supplier_product_price'",
        ).getSingle();
        final pendingBefore = await db.customSelect(
          "SELECT COUNT(*) AS n FROM pending_sync_changes "
          "WHERE entity_type = 'supplier_product_price'",
        ).getSingle();
        await expectLater(
          store.commerce.addOrUpdateSupplierProductPrice(
            SupplierProductPrice(
              id: 'missing-reference',
              productId: '',
              supplierId: 'supplier-a',
              cost: 1,
            ),
          ),
          throwsArgumentError,
        );
        await expectLater(
          store.commerce.addOrUpdateSupplierProductPrice(
            SupplierProductPrice(
              id: 'negative-cost',
              productId: 'valid-product-id',
              supplierId: 'supplier-a',
              cost: -0.01,
            ),
          ),
          throwsArgumentError,
        );
        expect(
          store.commerce.supplierProductPriceFor(
            productId: 'valid-product-id',
            supplierId: 'supplier-a',
          ),
          isNull,
        );
        final persistedRejectedRows = await db.customSelect(
          "SELECT id, cost FROM supplier_product_prices "
          "WHERE id IN ('missing-reference', 'negative-cost') "
          "AND deleted_at = ''",
        ).get();
        expect(persistedRejectedRows, isEmpty);
        final eventsAfter = await db.customSelect(
          "SELECT COUNT(*) AS n FROM sync_events "
          "WHERE entity_type = 'supplier_product_price'",
        ).getSingle();
        final pendingAfter = await db.customSelect(
          "SELECT COUNT(*) AS n FROM pending_sync_changes "
          "WHERE entity_type = 'supplier_product_price'",
        ).getSingle();
        expect(eventsAfter.read<int>('n'), eventsBefore.read<int>('n'));
        expect(pendingAfter.read<int>('n'), pendingBefore.read<int>('n'));
      },
    );

    test(
      'purchase price history lists supplier receipts and comparison sorts supplier costs',
      () async {
        final product = support.phase5Product(
          id: 'purchase-insight-product',
          code: 'PUR-INSIGHT',
          stock: 0,
        );
        await store.catalog.addOrUpdateProduct(product);
        await store.commerce.createPurchase(
          supplierId: 'supplier-cost-a',
          supplierName: 'Supplier Cost A',
          paymentMethod: 'Credit',
          paymentStatus: 'credit',
          items: const [
            PurchaseItem(
              productId: 'purchase-insight-product',
              productName: 'Purchase Insight Product',
              quantity: 2,
              unitCost: 8,
            ),
          ],
        );
        await store.commerce.createPurchase(
          supplierId: 'supplier-cost-b',
          supplierName: 'Supplier Cost B',
          paymentMethod: 'Credit',
          paymentStatus: 'credit',
          items: const [
            PurchaseItem(
              productId: 'purchase-insight-product',
              productName: 'Purchase Insight Product',
              quantity: 4,
              unitCost: 3,
            ),
          ],
        );

        final history =
            store.commerce.purchasePriceHistoryForProduct(product.id);
        expect(history, hasLength(2));
        expect(
          history.map((row) => row.supplierId).toSet(),
          {'supplier-cost-a', 'supplier-cost-b'},
        );
        expect(
          history.map((row) => row.unitCost).toSet(),
          {8.0, 3.0},
        );

        final comparison =
            store.commerce.supplierPriceComparisonForProduct(product.id);
        expect(comparison, hasLength(2));
        expect(
          comparison.map((row) => row.unitCost).toList(),
          [3, 8],
        );
        expect(
          comparison.map((row) => row.supplierId).toSet(),
          {'supplier-cost-a', 'supplier-cost-b'},
        );
      },
    );
  });

  group('Products page source contracts', () {
    late String source;

    setUp(() {
      source = readProductsPageImplementationSource();
    });

    test(
      'catalog manager edits each lookup type and limits delete to supported types',
      () {
        expect(source, contains('showDialog<CatalogItem>'));
        expect(source, contains('addOrUpdateCategory(item)'));
        expect(source, contains('addOrUpdateBrand(item)'));
        expect(source, contains('addOrUpdateUnit(item)'));
        expect(
          source,
          contains("widget.type == 'category' || widget.type == 'unit'"),
        );
        expect(source, contains('if (!_supportsDelete) return;'));
        expect(source, contains('replaceAndDeleteCatalogItem('));
      },
    );

    test(
      'price-list print path limits selected fields and sends product data to PDF service',
      () {
        expect(source, contains('selections.length >= 8'));
        expect(source, contains('if (selections.isEmpty) return;'));
        expect(source, contains('PriceListPdfService.printPriceList('));
        expect(source, contains('products: products'));
        expect(source, contains('fields: selection.toList(growable: false)'));
      },
    );

    test(
      'AUD-T01C-M02-W3-PRD-001-X-01 product editor routes quick add to the sales grid store',
      () {
        expect(source, contains('await widget.store.catalog.addOrUpdateProduct(result.product);'));
        expect(source, contains('if (result.addToQuickProducts)'));
        expect(source, contains('await _addProductToQuickProducts(result.product, tr);'));
        expect(source, contains("sale_quick_product_pages_v1"));
        expect(source, contains('List.generate(12'));
        expect(source, contains("slot['productId'] == product.id"));
        expect(source, contains('shortName.substring(0, 14)'));
        expect(source, contains('LocalDatabaseService.setString'));
      },
    );

    test(
      'CSV supplier-price import validates rows and returns normalized supplier entries',
      () {
        expect(source, contains("allowedExtensions: ['csv']"));
        expect(source, contains('if (bytes == null || bytes.isEmpty) return;'));
        expect(source, contains('for (final rawLine in lines.skip(1))'));
        expect(source, contains('if (supplier == null) continue;'));
        expect(source, contains('if (cost == null || cost < 0) continue;'));
        expect(source, contains("cols[2].toUpperCase() == 'LBP'"));
        expect(source, contains('onChanged(updated);'));
      },
    );

    test(
      'extra sale-unit add and remove actions emit the updated draft list',
      () {
        expect(source, contains('..add(_SaleUnitDraft('));
        expect(source, contains('onChanged(next);'));
        expect(source, contains('..removeAt(index);'));
      },
    );

    test(
      'AUD-T01C-W10-PRD-021-X-01 product editor supplier drafts reach commerce persistence',
      () {
        expect(source, contains('_buildSupplierPriceCard'));
        expect(
          source,
          contains('supplierPriceSave: () => _saveSupplierPriceDrafts(_productId)'),
        );
        expect(source, contains('await result.supplierPriceSave!();'));
        expect(
          source,
          contains('onChanged(prices.where((row) => row.id != item.id).toList());'),
        );
        expect(
          source,
          contains('addOrUpdateSupplierProductPrice(item.copyWith(productId: productId))'),
        );
        expect(
          source,
          contains('if (!activeDraftIds.contains(item.id))'),
        );
        expect(source, contains('deleteSupplierProductPrice(item.id)'));
      },
    );

    test(
      'purchase supplier-price learning waits for confirmation and skips unchanged costs',
      () {
        final purchaseSource = readPurchaseSupplierPriceUpdateSource();
        expect(
          purchaseSource,
          contains('final latestByProduct = <String, PurchaseItem>{};'),
        );
        expect(purchaseSource, contains('if (!hasChanged) continue;'));
        expect(purchaseSource, contains('if (shouldUpdate != true) return;'));
        expect(
          purchaseSource,
          contains('addOrUpdateSupplierProductPrice(price)'),
        );
      },
    );

    test(
      'product editor presents current inventory, last-purchase, and reference costs',
      () {
        expect(source, contains('FutureBuilder<ProductCostSnapshot>'));
        expect(source, contains('value.currentInventoryUnitCost'));
        expect(source, contains('value.batchCount'));
        expect(source, contains('value.lastPurchaseUnitCost'));
        expect(source, contains('value.referenceUnitCost'));
      },
    );
  });
}
