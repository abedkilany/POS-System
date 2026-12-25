import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/supplier_product_price.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M02-W2-PRD-020-FA failed supplier price update exposes cache and outbox divergence',
    () async {
      final store = await support.readyPhase5SqliteStore();
      final product = support.phase5Product(
        id: 'm02-w2-supplier-price-failure-product',
        code: 'M02-W2-SUP-FAIL',
        stock: 0,
        cost: 1,
      );
      await store.catalog.addOrUpdateProduct(product);
      const priceId = 'm02-w2-supplier-price-failure-row';
      final original = SupplierProductPrice(
        id: priceId,
        productId: product.id,
        supplierId: 'm02-w2-supplier',
        cost: 2,
      );
      await store.commerce.addOrUpdateSupplierProductPrice(original);
      final db = SqliteMigrationManager.database!;
      final baselineUpdateCount = await db.customSelect(
        '''SELECT COUNT(*) AS n FROM sync_events
           WHERE entity_type = 'supplier_product_price'
             AND entity_id = ? AND operation = 'update' ''',
        variables: const <Variable<Object>>[Variable<String>(priceId)],
      ).getSingle();

      await db.customStatement('''
        CREATE TRIGGER m02_w2_abort_supplier_price_update
        BEFORE INSERT ON supplier_product_prices
        WHEN NEW.id = '$priceId'
        BEGIN
          SELECT RAISE(ABORT, 'injected supplier price persistence failure');
        END
      ''');
      await expectLater(
        store.commerce.addOrUpdateSupplierProductPrice(
          original.copyWith(cost: 2.5),
        ),
        throwsA(anything),
      );
      await db.customStatement(
        'DROP TRIGGER m02_w2_abort_supplier_price_update',
      );

      expect(
        store.commerce
            .supplierProductPriceFor(
              productId: product.id,
              supplierId: original.supplierId,
            )!
            .cost,
        2.5,
      );
      final durable = await db.customSelect(
        '''SELECT cost, version, price_history_json FROM supplier_product_prices
           WHERE id = ? AND deleted_at = '' ''',
        variables: const <Variable<Object>>[Variable<String>(priceId)],
      ).getSingle();
      expect(durable.read<double>('cost'), 2);
      expect(durable.read<int>('version'), 1);
      expect(durable.read<String>('price_history_json'), '[]');
      final updateEvents = await db.customSelect(
        '''SELECT COUNT(*) AS n FROM sync_events
           WHERE entity_type = 'supplier_product_price'
             AND entity_id = ? AND operation = 'update' ''',
        variables: const <Variable<Object>>[Variable<String>(priceId)],
      ).getSingle();
      expect(
        updateEvents.read<int>('n'),
        baselineUpdateCount.read<int>('n') + 1,
      );
      final attemptedEvent = await db.customSelect(
        '''SELECT operation, payload_json FROM sync_events
           WHERE entity_type = 'supplier_product_price'
             AND entity_id = ? AND operation = 'update'
           ORDER BY sequence DESC LIMIT 1''',
        variables: const <Variable<Object>>[Variable<String>(priceId)],
      ).getSingle();
      expect(attemptedEvent.read<String>('operation'), 'update');
      final attemptedPayload =
          jsonDecode(attemptedEvent.read<String>('payload_json'))
              as Map<String, dynamic>;
      expect(attemptedPayload['id'], priceId);
      expect(attemptedPayload['productId'], product.id);
      expect(attemptedPayload['supplierId'], original.supplierId);
      expect((attemptedPayload['cost'] as num).toDouble(), 2.5);
    },
  );
}
