import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/supplier.dart';
import 'package:ventio/models/supplier_product_price.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-R17-PRD021-FA-01 failed supplier price deletion preserves cache and durable outbox then retries',
    () async {
      final store = await support.readyPhase5SqliteStore();
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'r17-prd021-manager',
          fullName: 'R17 Supplier Price Manager',
          username: 'r17-prd021-manager',
          passwordHash: '',
          roleId: 'r17-prd021-manager-role',
          extraPermissions: <String>{AppPermission.suppliersManage},
        ),
        currentRole: 'r17-prd021-manager-role',
        permissions: const <String>{AppPermission.suppliersManage},
        rememberLogin: false,
      );
      final product = support.phase5Product(
        id: 'r17-prd021-product',
        code: 'R17-PRD021',
      );
      await store.catalog.addOrUpdateProduct(product);
      await store.commerce.addOrUpdateSupplier(
        Supplier(
          id: 'r17-prd021-supplier',
          name: 'R17 supplier',
          phone: '',
          address: '',
          notes: '',
        ),
      );
      final price = SupplierProductPrice(
        id: 'r17-prd021-price',
        productId: product.id,
        supplierId: 'r17-prd021-supplier',
        cost: 17.25,
        priceHistory: <SupplierProductPriceHistoryEntry>[
          SupplierProductPriceHistoryEntry(
            oldCost: 15,
            newCost: 17.25,
            currency: 'USD',
          ),
        ],
      );
      await store.commerce.addOrUpdateSupplierProductPrice(price);
      final db = SqliteMigrationManager.database!;

      Future<Map<String, List<Map<String, dynamic>>>> snapshot() async {
        final result = <String, List<Map<String, dynamic>>>{};
        for (final table in <String>[
          'supplier_product_prices',
          'pending_sync_changes',
          'sync_events',
          'sync_queue',
        ]) {
          final rows = await db.customSelect('SELECT * FROM $table').get();
          final values = rows.map((row) => row.data).toList()
            ..sort((a, b) => a.toString().compareTo(b.toString()));
          result[table] = values;
        }
        return result;
      }

      final durableBefore = await snapshot();
      final cachedBefore = store.commerce.supplierProductPriceFor(
        productId: product.id,
        supplierId: price.supplierId,
      )!;
      expect(cachedBefore.isDeleted, isFalse);
      await db.customStatement('''
        CREATE TEMP TRIGGER r17_fail_supplier_price_delete
        BEFORE INSERT ON supplier_product_prices
        WHEN NEW.id = '${price.id}'
        BEGIN
          SELECT RAISE(ABORT, 'injected R17 supplier product price delete failure');
        END
      ''');
      try {
        await expectLater(
          store.commerce.deleteSupplierProductPrice(price.id),
          throwsA(
            predicate<Object>(
              (error) => error
                  .toString()
                  .contains('injected R17 supplier product price delete failure'),
            ),
          ),
        );
      } finally {
        await db.customStatement(
          'DROP TRIGGER IF EXISTS r17_fail_supplier_price_delete',
        );
      }

      expect(await snapshot(), durableBefore);
      final cachedAfterFailure = store.commerce.supplierProductPriceFor(
        productId: product.id,
        supplierId: price.supplierId,
      )!;
      expect(cachedAfterFailure.isDeleted, isFalse);
      expect(cachedAfterFailure.version, cachedBefore.version);
      expect(cachedAfterFailure.priceHistory, hasLength(1));

      await store.commerce.deleteSupplierProductPrice(price.id);
      expect(
        store.commerce.supplierProductPriceFor(
          productId: product.id,
          supplierId: price.supplierId,
        ),
        isNull,
      );
      final durableAfterRetry = await snapshot();
      final persistedPrice = durableAfterRetry['supplier_product_prices']!
          .singleWhere((row) => row['id'] == price.id);
      expect(persistedPrice['deleted_at'], isNotNull);
      final deleteEvents = durableAfterRetry['sync_events']!
          .where(
            (row) =>
                row['entity_type'] == 'supplier_product_price' &&
                row['entity_id'] == price.id &&
                row['operation'] == 'delete',
          )
          .toList();
      expect(deleteEvents, hasLength(1));
      expect(
        durableAfterRetry['pending_sync_changes']!
            .where(
              (row) =>
                  row['entity_type'] == 'supplier_product_price' &&
                  row['entity_id'] == price.id &&
                  row['operation'] == 'delete',
            )
            .length,
        1,
      );
    },
  );
}
