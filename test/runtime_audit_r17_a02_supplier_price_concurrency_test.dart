import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/supplier.dart';
import 'package:ventio/models/supplier_product_price.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Future<int> _count(String sql, List<Variable<Object>> variables) async {
  final row = await SqliteMigrationManager.database!.customSelect(
    sql,
    variables: variables,
  ).getSingle();
  return row.read<int>('count');
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-R17-A02-PRD020-CO-01 concurrent supplier price writes serialize same-row history and independent row state',
    () async {
      final store = await support.readyPhase5SqliteStore();
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'r17-prd020-manager',
          fullName: 'R17 Supplier Price Manager',
          username: 'r17-prd020-manager',
          passwordHash: '',
          roleId: 'r17-prd020-manager-role',
          extraPermissions: <String>{AppPermission.suppliersManage},
        ),
        currentRole: 'r17-prd020-manager-role',
        permissions: const <String>{AppPermission.suppliersManage},
        rememberLogin: false,
      );
      final product = support.phase5Product(
        id: 'r17-prd020-product',
        code: 'R17-PRD020',
      );
      await store.catalog.addOrUpdateProduct(product);
      await store.commerce.addOrUpdateSupplier(
        Supplier(
          id: 'r17-prd020-supplier-a',
          name: 'Supplier A',
          phone: '',
          address: '',
          notes: '',
        ),
      );
      await store.commerce.addOrUpdateSupplier(
        Supplier(
          id: 'r17-prd020-supplier-b',
          name: 'Supplier B',
          phone: '',
          address: '',
          notes: '',
        ),
      );
      final first = SupplierProductPrice(
        id: 'r17-prd020-price-a',
        productId: product.id,
        supplierId: 'r17-prd020-supplier-a',
        cost: 10,
        isPreferred: true,
      );
      final independent = SupplierProductPrice(
        id: 'r17-prd020-price-b',
        productId: product.id,
        supplierId: 'r17-prd020-supplier-b',
        cost: 30,
      );
      await store.commerce.addOrUpdateSupplierProductPrice(first);
      await store.commerce.addOrUpdateSupplierProductPrice(independent);

      await Future.wait(<Future<void>>[
        store.commerce.addOrUpdateSupplierProductPrice(first.copyWith(cost: 12)),
        store.commerce.addOrUpdateSupplierProductPrice(first.copyWith(cost: 14)),
        store.commerce.addOrUpdateSupplierProductPrice(
          independent.copyWith(cost: 33),
        ),
      ]);

      final cachedFirst = store.commerce.supplierProductPriceFor(
        productId: product.id,
        supplierId: first.supplierId,
      )!;
      final cachedIndependent = store.commerce.supplierProductPriceFor(
        productId: product.id,
        supplierId: independent.supplierId,
      )!;
      expect(cachedFirst.cost, 14);
      expect(cachedFirst.version, 3);
      expect(cachedFirst.priceHistory, hasLength(2));
      expect(cachedFirst.priceHistory[0].oldCost, 10);
      expect(cachedFirst.priceHistory[0].newCost, 12);
      expect(cachedFirst.priceHistory[1].oldCost, 12);
      expect(cachedFirst.priceHistory[1].newCost, 14);
      expect(cachedIndependent.cost, 33);
      expect(cachedIndependent.version, 2);

      final db = SqliteMigrationManager.database!;
      for (final expected in <(String, double, int)>[
        (first.id, 14, 3),
        (independent.id, 33, 2),
      ]) {
        final row = await db.customSelect(
          'SELECT cost, version, price_history_json FROM supplier_product_prices WHERE id = ?',
          variables: <Variable<Object>>[Variable<String>(expected.$1)],
        ).getSingle();
        expect(row.read<double>('cost'), expected.$2);
        expect(row.read<int>('version'), expected.$3);
        final history = jsonDecode(row.read<String>('price_history_json')) as List;
        expect(history, hasLength(expected.$1 == first.id ? 2 : 1));
        if (expected.$1 == independent.id) {
          expect((history.single as Map)['oldCost'], 30);
          expect((history.single as Map)['newCost'], 33);
        }
      }
      expect(cachedIndependent.priceHistory, hasLength(1));
      expect(cachedIndependent.priceHistory.single.oldCost, 30);
      expect(cachedIndependent.priceHistory.single.newCost, 33);
      expect(
        await _count(
          "SELECT COUNT(*) AS count FROM sync_events WHERE entity_type = 'supplier_product_price' AND entity_id = ? AND operation = 'update'",
          <Variable<Object>>[Variable<String>(first.id)],
        ),
        2,
      );
      expect(
        await _count(
          "SELECT COUNT(*) AS count FROM sync_events WHERE entity_type = 'supplier_product_price' AND entity_id = ? AND operation = 'update'",
          <Variable<Object>>[Variable<String>(independent.id)],
        ),
        1,
      );
      expect(
        await _count(
          "SELECT COUNT(*) AS count FROM sync_queue q JOIN sync_events e ON e.id = q.change_id WHERE e.entity_type = 'supplier_product_price' AND e.operation = 'update' AND e.entity_id IN (?, ?)",
          <Variable<Object>>[
            Variable<String>(first.id),
            Variable<String>(independent.id),
          ],
        ),
        greaterThanOrEqualTo(3),
      );
    },
  );
}
