import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/purchase_item.dart';
import 'package:ventio/models/sale_item.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Future<AppStore> _storeWithDeliveryNoteSale() async {
  final store = await support.readyPhase5SqliteStore();
  await store.catalog.addOrUpdateProduct(support.phase5Product(
    id: 'r12-dlv003-product',
    code: 'R12-DLV003',
    name: 'Delivery retry fixture',
    stock: 0,
    price: 10,
    cost: 4,
  ));
  await store.commerce.createPurchase(
    supplierId: 'r12-dlv003-supplier',
    supplierName: 'Delivery retry supplier',
    receiveNow: true,
    paymentMethod: 'Credit',
    paymentStatus: 'credit',
    items: const <PurchaseItem>[
      PurchaseItem(
        productId: 'r12-dlv003-product',
        productName: 'Delivery retry fixture',
        quantity: 2,
        unitCost: 4,
      ),
    ],
  );
  final sale = await store.commerce.createSale(
    customerId: 'r12-dlv003-customer',
    customerName: 'Delivery retry customer',
    paymentMethod: 'Credit',
    paymentStatus: 'credit',
    items: const <SaleItem>[
      SaleItem(
        productId: 'r12-dlv003-product',
        productName: 'Delivery retry fixture',
        quantity: 1,
        unitPrice: 10,
      ),
    ],
  );
  final note = await store.commerce.createDeliveryNoteFromSale(sale.id);
  expect(note.isDeleted, isFalse);
  return store;
}

Future<Map<String, List<Map<String, Object?>>>> _effects(String id) async {
  final db = SqliteMigrationManager.database!;
  Future<List<Map<String, Object?>>> query(
    String sql,
    List<Variable<Object>> variables,
  ) async => (await db.customSelect(sql, variables: variables)
          .get())
      .map((row) => Map<String, Object?>.from(row.data))
      .toList();

  final idVariable = <Variable<Object>>[Variable<String>(id)];
  return <String, List<Map<String, Object?>>>{
    'delivery_note': await query(
      'SELECT * FROM delivery_notes WHERE id = ?',
      idVariable,
    ),
    'items': await query(
      'SELECT * FROM delivery_note_items WHERE delivery_note_id = ? ORDER BY line_no, id',
      idVariable,
    ),
    'events': await query(
      "SELECT * FROM sync_events WHERE entity_type = 'delivery_note' AND entity_id = ? ORDER BY sequence, id",
      idVariable,
    ),
    'pending': await query(
      "SELECT * FROM pending_sync_changes WHERE entity_type = 'delivery_note' AND entity_id = ? ORDER BY sequence, id",
      idVariable,
    ),
    'queue': await query(
      '''
      SELECT q.* FROM sync_queue q
      JOIN pending_sync_changes p ON p.event_id = q.change_id
      WHERE p.entity_type = 'delivery_note' AND p.entity_id = ?
      ORDER BY q.id
      ''',
      idVariable,
    ),
  };
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'replaying delivery note deletion preserves one tombstone and one sync effect',
    () async {
      final store = await _storeWithDeliveryNoteSale();
      final note = store.commerce.deliveryNotes.single;

      final db = SqliteMigrationManager.database!;
      final beforeFailure = await _effects(note.id);
      await db.customStatement('''
        CREATE TEMP TRIGGER r12_dlv003_abort_delete_event
        BEFORE INSERT ON sync_events
        WHEN NEW.entity_type = 'delivery_note' AND NEW.entity_id = '${note.id}'
          AND NEW.operation = 'delete'
        BEGIN SELECT RAISE(ABORT, 'injected delivery deletion outbox failure'); END
      ''');
      try {
        await expectLater(store.commerce.deleteDeliveryNote(note.id),
          throwsA(predicate<Object>((error) => error.toString()
              .contains('injected delivery deletion outbox failure'))));
      } finally {
        await db.customStatement('DROP TRIGGER IF EXISTS r12_dlv003_abort_delete_event');
      }
      expect(await _effects(note.id), beforeFailure);
      expect(store.commerce.deliveryNotes.singleWhere((item) => item.id == note.id)
          .isDeleted, isFalse);

      await Future.wait<void>([
        store.commerce.deleteDeliveryNote(note.id),
        store.commerce.deleteDeliveryNote(note.id),
      ]);
      final beforeRetry = await _effects(note.id);
      final tombstone = beforeRetry['delivery_note']!;
      final events = beforeRetry['events']!;
      expect(tombstone, hasLength(1));
      expect(beforeRetry['items'], beforeFailure['items']);
      expect(tombstone.single['deleted_at'], isNot(''));
      expect(
        events.where((row) =>
            row['entity_type'] == 'delivery_note' && row['operation'] == 'delete'),
        hasLength(1),
      );

      await store.runtime.reloadAllAfterDatabaseChange();
      await store.commerce.deleteDeliveryNote(note.id);

      expect(await _effects(note.id), beforeRetry);
      expect(
        store.commerce.deliveryNotes.singleWhere((item) => item.id == note.id)
            .isDeleted,
        isTrue,
      );
    },
  );
}
