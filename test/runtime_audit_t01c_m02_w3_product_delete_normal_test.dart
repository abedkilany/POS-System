import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/supplier.dart';
import 'package:ventio/models/supplier_product_price.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M02-W3-PRD-003-N-01 delete product records durable deletion',
    () async {
      final store = await support.readyPhase5SqliteStore();
      const productId = 'm02-w3-product-delete';
      await store.catalog.addOrUpdateProduct(support.phase5Product(
        id: productId,
        code: 'M02-W3-PRODUCT-DELETE',
        stock: 0,
      ));
      await store.commerce.addOrUpdateSupplier(
        Supplier(
          id: 'm02-w3-product-delete-supplier',
          name: 'M02 W3 Delete Supplier',
          phone: '',
          address: '',
          notes: '',
        ),
      );
      final supplierPrice = SupplierProductPrice(
        id: 'm02-w3-product-delete-supplier-price',
        productId: productId,
        supplierId: 'm02-w3-product-delete-supplier',
        cost: 4.25,
      );
      await store.commerce.addOrUpdateSupplierProductPrice(supplierPrice);

      await store.catalog.deleteProduct(productId);

      expect(store.catalog.productById(productId), isNull);
      final db = SqliteMigrationManager.database!;
      final productRow = await db.customSelect(
        'SELECT id, deleted_at FROM products WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(productId)],
      ).getSingle();
      expect(productRow.read<String>('id'), productId);
      expect(productRow.read<String>('deleted_at'), isNotEmpty);
      final supplierPriceRow = await db.customSelect(
        'SELECT id, product_id, supplier_id, deleted_at, notes '
        'FROM supplier_product_prices WHERE id = ?',
        variables: <Variable<Object>>[
          Variable<String>(supplierPrice.id),
        ],
      ).getSingle();
      expect(supplierPriceRow.read<String>('id'), supplierPrice.id);
      expect(supplierPriceRow.read<String>('product_id'), productId);
      expect(
        supplierPriceRow.read<String>('supplier_id'),
        supplierPrice.supplierId,
      );
      expect(supplierPriceRow.read<String>('deleted_at'), isNotEmpty);
      expect(supplierPriceRow.read<String>('notes'), contains('Product deleted'));
      expect(
        store.commerce.supplierProductPricesForProduct(productId)
            .singleWhere((price) => price.id == supplierPrice.id)
            .isDeleted,
        isTrue,
      );
      final productSync = await db.customSelect(
        "SELECT entity_id, operation, payload_json FROM pending_sync_changes "
        "WHERE entity_type = 'product' AND entity_id = ?",
        variables: <Variable<Object>>[Variable<String>(productId)],
      ).getSingle();
      expect(productSync.read<String>('entity_id'), productId);
      expect(productSync.read<String>('operation'), 'delete');
      final productSyncPayload =
          jsonDecode(productSync.read<String>('payload_json')) as Map;
      expect(productSyncPayload['id'], productId);
      expect(productSyncPayload['deletedAt'], isNotNull);
      final supplierPriceSync = await db.customSelect(
        "SELECT entity_id, operation, payload_json FROM pending_sync_changes "
        "WHERE entity_type = 'supplier_product_price' AND entity_id = ?",
        variables: <Variable<Object>>[
          Variable<String>(supplierPrice.id),
        ],
      ).getSingle();
      expect(supplierPriceSync.read<String>('entity_id'), supplierPrice.id);
      expect(supplierPriceSync.read<String>('operation'), 'delete');
      final supplierPriceSyncPayload =
          jsonDecode(supplierPriceSync.read<String>('payload_json')) as Map;
      expect(supplierPriceSyncPayload['productId'], productId);
      expect(supplierPriceSyncPayload['id'], supplierPrice.id);
      expect(supplierPriceSyncPayload['deletedAt'], isNotNull);
      final deleteEvent = await db.customSelect(
        "SELECT entity_id, operation FROM sync_events "
        "WHERE entity_type = 'product' AND entity_id = ? "
        "AND operation = 'delete'",
        variables: <Variable<Object>>[Variable<String>(productId)],
      ).getSingle();
      expect(deleteEvent.read<String>('entity_id'), productId);
      expect(deleteEvent.read<String>('operation'), 'delete');
    },
  );

  test(
    'AUD-T01C-M02-W3-PRD-012-FA-01 failed product delete exposes cache and SQLite divergence',
    () async {
      final store = await support.readyPhase5SqliteStore();
      const productId = 'm02-w3-product-delete-failure';
      await store.catalog.addOrUpdateProduct(support.phase5Product(
        id: productId,
        code: 'M02-W3-DELETE-FAILURE',
        stock: 0,
      ));
      final db = SqliteMigrationManager.database!;
      await db.customStatement('''
        CREATE TEMP TRIGGER w3_reject_product_delete
        BEFORE INSERT ON products
        WHEN NEW.id = '$productId' AND NEW.deleted_at <> ''
        BEGIN
          SELECT RAISE(ABORT, 'injected W3 product delete write failure');
        END
      ''');
      try {
        await expectLater(
          store.catalog.deleteProduct(productId),
          throwsA(anything),
        );

        expect(store.catalog.productById(productId), isNull);
        final persistedProduct = await db.customSelect(
          'SELECT id, deleted_at FROM products WHERE id = ?',
          variables: <Variable<Object>>[Variable<String>(productId)],
        ).getSingle();
        expect(persistedProduct.read<String>('id'), productId);
        expect(persistedProduct.read<String>('deleted_at'), isEmpty);
      } finally {
        await db.customStatement(
          'DROP TRIGGER IF EXISTS w3_reject_product_delete',
        );
      }
    },
  );
}
