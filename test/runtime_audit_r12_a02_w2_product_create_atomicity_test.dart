import 'dart:io';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/models/product.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

String _source(String path) =>
    File(path).readAsStringSync().replaceAll('\r\n', '\n');

Future<int> _count(String table, String where, List<Variable<Object>> vars) async {
  final row = await SqliteMigrationManager.database!.customSelect(
    'SELECT COUNT(*) AS n FROM $table WHERE $where',
    variables: vars,
  ).getSingle();
  return (row.data['n'] as num).toInt();
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-R12-A02-W2-PRD001-RI-01 replaying the same product intent keeps one product and opening stock effect',
    () async {
      final store = await support.readyPhase5SqliteStore();
      final db = SqliteMigrationManager.database!;
      final product = Product(
        id: 'r12-product-replay',
        name: 'R12 replay product',
        code: 'R12-PRD-REPLAY',
        price: 2,
        cost: 1,
        stock: 3,
        category: 'General',
        trackStock: true,
      );

      await store.catalog.addOrUpdateProduct(product);
      await store.catalog.addOrUpdateProduct(product);

      final idVars = <Variable<Object>>[Variable<String>(product.id)];
      expect(await _count('products', 'id = ?', idVars), 1);
      expect(
        await _count(
          'stock_movements',
          "product_id = ? AND movement_type = 'opening_stock' AND deleted_at = ''",
          idVars,
        ),
        1,
      );
      expect(store.catalog.products.where((item) => item.id == product.id), hasLength(1));
    },
  );

  test(
    'AUD-T01C-R12-A02-W2-PRD001-FA-01 opening stock failure rolls back product, movement, and sync rows',
    () async {
      final store = await support.readyPhase5SqliteStore();
      final db = SqliteMigrationManager.database!;
      final product = Product(
        id: 'r12-product-opening-failure',
        name: 'R12 opening failure product',
        code: 'R12-PRD-FAIL',
        price: 2,
        cost: 1,
        stock: 3,
        category: 'General',
        trackStock: true,
      );
      await db.customStatement('''
        CREATE TEMP TRIGGER r12_product_opening_movement_failure
        BEFORE INSERT ON stock_movements
        WHEN NEW.product_id = '${product.id}'
          AND NEW.movement_type = 'opening_stock'
        BEGIN SELECT RAISE(ABORT, 'R12 injected product opening movement failure'); END
        ''');

      await expectLater(
        store.catalog.addOrUpdateProduct(product),
        throwsA(predicate<Object>((error) => error
            .toString()
            .contains('R12 injected product opening movement failure'))),
      );

      expect(store.catalog.productById(product.id), isNull);
      final idVars = <Variable<Object>>[Variable<String>(product.id)];
      expect(await _count('products', 'id = ?', idVars), 0);
      expect(await _count('stock_movements', 'product_id = ?', idVars), 0);
      expect(
        await _count(
          'sync_events',
          "entity_type = 'product' AND entity_id = ?",
          idVars,
        ),
        0,
      );
      expect(
        await _count(
          'pending_sync_changes',
          "event_id IN (SELECT id FROM sync_events WHERE entity_id = ?)",
          idVars,
        ),
        0,
      );
      await db.customStatement('DROP TRIGGER r12_product_opening_movement_failure');
    },
  );

  test('Products and Purchases quick product routes persist through the same catalog boundary',
      () {
    final productsSource = _source('lib/features/products/products_page_methods_02.dart');
    final purchasesSource = _source(
      'lib/features/purchases/purchases_page_dialog_actions_01.dart',
    );
    expect(productsSource, contains('await widget.store.catalog.addOrUpdateProduct(result.product);'));
    expect(purchasesSource, contains('await widget.store.catalog.addOrUpdateProduct(created);'));
  });
}
