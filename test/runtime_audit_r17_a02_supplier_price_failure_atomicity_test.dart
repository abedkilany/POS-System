import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/supplier.dart';
import 'package:ventio/models/supplier_product_price.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Future<int> _count(String table, String where, List<Variable<Object>> vars) async {
  final row = await SqliteMigrationManager.database!.customSelect(
    'SELECT COUNT(*) AS count FROM $table WHERE $where',
    variables: vars,
  ).getSingle();
  return row.read<int>('count');
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-R17-A02-PRD020-FA-01 supplier price update failure preserves cache, history, event and queue preimages then retries',
    () async {
      final store = await support.readyPhase5SqliteStore();
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'r17-prd020-failure-manager',
          fullName: 'R17 Supplier Price Manager',
          username: 'r17-prd020-failure-manager',
          passwordHash: '',
          roleId: 'r17-prd020-failure-role',
          extraPermissions: <String>{AppPermission.suppliersManage},
        ),
        currentRole: 'r17-prd020-failure-role',
        permissions: const <String>{AppPermission.suppliersManage},
        rememberLogin: false,
      );
      final product = support.phase5Product(
        id: 'r17-prd020-failure-product',
        code: 'R17-PRD020-FA',
      );
      await store.catalog.addOrUpdateProduct(product);
      await store.commerce.addOrUpdateSupplier(
        Supplier(
          id: 'r17-prd020-failure-supplier',
          name: 'R17 Supplier',
          phone: '',
          address: '',
          notes: '',
        ),
      );
      final price = SupplierProductPrice(
        id: 'r17-prd020-failure-price',
        productId: product.id,
        supplierId: 'r17-prd020-failure-supplier',
        cost: 8,
      );
      await store.commerce.addOrUpdateSupplierProductPrice(price);
      final db = SqliteMigrationManager.database!;
      final cacheBefore = store.commerce.supplierProductPriceFor(
        productId: product.id,
        supplierId: price.supplierId,
      )!;

      Future<Map<String, Object?>> sqlRow() async =>
          (await db.customSelect(
            'SELECT cost, version, price_history_json FROM supplier_product_prices WHERE id = ?',
            variables: <Variable<Object>>[Variable<String>(price.id)],
          ).getSingle()).data;

      final durableBefore = await sqlRow();
      final eventCountBefore = await _count(
        'sync_events',
        "entity_type = 'supplier_product_price' AND entity_id = ? AND operation = 'update'",
        <Variable<Object>>[Variable<String>(price.id)],
      );
      final pendingCountBefore = await _count(
        'pending_sync_changes',
        'entity_type = ? AND entity_id = ? AND operation = ?',
        <Variable<Object>>[
          const Variable<String>('supplier_product_price'),
          Variable<String>(price.id),
          const Variable<String>('update'),
        ],
      );
      final queueCountBefore = await _count(
        'sync_queue',
        'change_id IN (SELECT id FROM sync_events WHERE entity_type = ? AND entity_id = ? AND operation = ?)',
        <Variable<Object>>[
          const Variable<String>('supplier_product_price'),
          Variable<String>(price.id),
          const Variable<String>('update'),
        ],
      );

      await db.customStatement('''
        CREATE TEMP TRIGGER r17_fail_supplier_price_update
        BEFORE INSERT ON supplier_product_prices
        WHEN NEW.id = '${price.id}' AND NEW.version = 2
        BEGIN SELECT RAISE(ABORT, 'injected R17 supplier price update failure'); END
      ''');
      try {
        await expectLater(
          store.commerce.addOrUpdateSupplierProductPrice(price.copyWith(cost: 10)),
          throwsA(predicate<Object>((error) => error
              .toString()
              .contains('injected R17 supplier price update failure'))),
        );
      } finally {
        await db.customStatement(
          'DROP TRIGGER IF EXISTS r17_fail_supplier_price_update',
        );
      }

      expect(await sqlRow(), durableBefore);
      final cacheAfterFailure = store.commerce.supplierProductPriceFor(
        productId: product.id,
        supplierId: price.supplierId,
      )!;
      expect(cacheAfterFailure.cost, cacheBefore.cost);
      expect(cacheAfterFailure.version, cacheBefore.version);
      expect(cacheAfterFailure.priceHistory, cacheBefore.priceHistory);
      expect(
        await _count(
          'sync_events',
          "entity_type = 'supplier_product_price' AND entity_id = ? AND operation = 'update'",
          <Variable<Object>>[Variable<String>(price.id)],
        ),
        eventCountBefore,
      );
      expect(
        await _count(
          'pending_sync_changes',
          'entity_type = ? AND entity_id = ? AND operation = ?',
          <Variable<Object>>[
            const Variable<String>('supplier_product_price'),
            Variable<String>(price.id),
            const Variable<String>('update'),
          ],
        ),
        pendingCountBefore,
      );
      expect(
        await _count(
          'sync_queue',
          'change_id IN (SELECT id FROM sync_events WHERE entity_type = ? AND entity_id = ? AND operation = ?)',
          <Variable<Object>>[
            const Variable<String>('supplier_product_price'),
            Variable<String>(price.id),
            const Variable<String>('update'),
          ],
        ),
        queueCountBefore,
      );

      await store.commerce.addOrUpdateSupplierProductPrice(price.copyWith(cost: 10));
      final retried = store.commerce.supplierProductPriceFor(
        productId: product.id,
        supplierId: price.supplierId,
      )!;
      expect(retried.cost, 10);
      expect(retried.version, 2);
      expect(retried.priceHistory, hasLength(1));
      expect((await sqlRow())['cost'], 10);
      expect((await sqlRow())['version'], 2);
      expect(
        await _count(
          'sync_events',
          "entity_type = 'supplier_product_price' AND entity_id = ? AND operation = 'update'",
          <Variable<Object>>[Variable<String>(price.id)],
        ),
        eventCountBefore + 1,
      );
      expect(
        await _count(
          'sync_queue',
          'change_id IN (SELECT id FROM sync_events WHERE entity_type = ? AND entity_id = ? AND operation = ?)',
          <Variable<Object>>[
            const Variable<String>('supplier_product_price'),
            Variable<String>(price.id),
            const Variable<String>('update'),
          ],
        ),
        queueCountBefore + 1,
      );
    },
  );
}
