import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/models/app_identity.dart';
import 'package:ventio/models/product.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

const _eligibleId = 'r17-a05-w3-aux004-eligible-product';
const _pendingId = 'r17-a05-w3-aux004-pending-product';

Future<List<Map<String, Object?>>> _rows(
  String sql, [
  List<Variable<Object>> variables = const <Variable<Object>>[],
]) async {
  final rows = await SqliteMigrationManager.database!
      .customSelect(sql, variables: variables)
      .get();
  return rows.map((row) => row.data).toList(growable: false);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'R17-A05-W3-02 AUX-004 traces physical tables and preserves pending tombstone',
    () async {
      final fixture = await M03Fixture.open(syncMode: SyncMode.directConnected);
      final store = fixture.store;
      Future<void> addAndDelete(String id, String code) async {
        await store.catalog.addOrUpdateProduct(
          Product(
            id: id,
            code: code,
            name: code,
            price: 4,
            cost: 2,
            stock: 0,
            category: 'Audit',
          ),
        );
        await store.catalog.deleteProduct(id);
      }

      await addAndDelete(_eligibleId, 'R17-A05-W3-ELIGIBLE');
      await store.sync.markAcknowledged(
        store.sync.changes.where((row) => row.entityId == _eligibleId).map((row) => row.id),
      );
      await addAndDelete(_pendingId, 'R17-A05-W3-PENDING');
      final pendingDelete = store.sync.changes.singleWhere(
        (row) => row.entityId == _pendingId && row.operation == 'delete',
      );
      expect(
        store.sync.pendingQueue.any((row) => row.changeId == pendingDelete.id),
        isTrue,
      );

      const productVariables = <Variable<Object>>[
        Variable<String>(_eligibleId),
        Variable<String>(_pendingId),
      ];
      final productPreimage = await _rows(
        'SELECT id, deleted_at FROM products WHERE id IN (?, ?) ORDER BY id',
        productVariables,
      );
      expect(productPreimage, hasLength(2));
      expect(productPreimage.every((row) => row['deleted_at'] != ''), isTrue);

      final mirrorPreimage = await _rows(
        "SELECT key, value FROM local_key_values WHERE key = 'products_v4'",
      );
      final syncEventsPreimage = await _rows(
        "SELECT * FROM sync_events WHERE entity_type = 'product' "
        'AND entity_id IN (?, ?) ORDER BY id',
        productVariables,
      );
      final pendingChangesPreimage = await _rows(
        "SELECT * FROM pending_sync_changes WHERE entity_type = 'product' "
        'AND entity_id IN (?, ?) ORDER BY id',
        productVariables,
      );
      await SqliteMigrationManager.database!.customStatement(
        "INSERT INTO product_sale_units (id, product_id) VALUES "
        "('r17-a05-w3-eligible-unit', ?), "
        "('r17-a05-w3-pending-unit', ?)",
        <Object?>[_eligibleId, _pendingId],
      );
      final syncQueuePreimage = await _rows(
        "SELECT q.* FROM sync_queue q JOIN sync_events e ON e.id = q.change_id "
        "WHERE e.entity_type = 'product' AND e.entity_id IN (?, ?) ORDER BY q.id",
        productVariables,
      );
      final sequencePreimage = await _rows(
        "SELECT key, value FROM migration_meta WHERE key = 'sync_sequence_v1'",
      );
      final dependentPreimage = await _rows(
        'SELECT product_id, id FROM product_sale_units '
        'WHERE product_id IN (?, ?) ORDER BY product_id, id',
        productVariables,
      );

      final removed = await store.sync.cleanupSoftDeletedRecords(
        retention: Duration.zero,
      );

      expect(removed, 1);
      expect(
        store.catalog.allProductsForDiagnostics.any((product) => product.id == _eligibleId),
        isFalse,
      );
      expect(
        store.catalog.allProductsForDiagnostics.any(
          (product) => product.id == _pendingId && product.isDeleted,
        ),
        isTrue,
      );

      expect(
        await _rows(
          'SELECT id, deleted_at FROM products WHERE id IN (?, ?) ORDER BY id',
          productVariables,
        ),
        hasLength(1),
      );
      expect(
        (await _rows(
          'SELECT id FROM products WHERE id IN (?, ?) ORDER BY id',
          productVariables,
        )).single['id'],
        _pendingId,
      );
      expect(
        await _rows(
          'SELECT product_id, id FROM product_sale_units '
          'WHERE product_id IN (?, ?) ORDER BY product_id, id',
          productVariables,
        ),
        dependentPreimage
            .where((row) => row['product_id'] == _pendingId)
            .toList(),
      );
      expect(
        await _rows(
          "SELECT key, value FROM local_key_values WHERE key = 'products_v4'",
        ),
        equals(mirrorPreimage),
      );
      expect(
        await _rows(
          "SELECT * FROM sync_events WHERE entity_type = 'product' "
          'AND entity_id IN (?, ?) ORDER BY id',
          productVariables,
        ),
        equals(syncEventsPreimage),
      );
      expect(
        await _rows(
          "SELECT * FROM pending_sync_changes WHERE entity_type = 'product' "
          'AND entity_id IN (?, ?) ORDER BY id',
          productVariables,
        ),
        equals(pendingChangesPreimage),
      );
      expect(
        await _rows(
          "SELECT q.* FROM sync_queue q JOIN sync_events e ON e.id = q.change_id "
          "WHERE e.entity_type = 'product' AND e.entity_id IN (?, ?) ORDER BY q.id",
          productVariables,
        ),
        equals(syncQueuePreimage),
      );
      expect(
        await _rows(
          "SELECT key, value FROM migration_meta WHERE key = 'sync_sequence_v1'",
        ),
        equals(sequencePreimage),
      );
    },
  );
}
