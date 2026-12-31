// T02 targeted integration: 508de89304f88b33b44ff8a83c7147e0b6a45ab7
// Original witness: test/runtime_audit_product_catalog_test.dart
// Only the ledger-routed test registrations are retained; runtime NOT_RUN.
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


  });

  group('Products page source contracts', () {
    late String source;

    setUp(() {
      source = readProductsPageImplementationSource();
    });








  });
}
