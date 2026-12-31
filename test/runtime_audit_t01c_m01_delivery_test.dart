import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/models/purchase_item.dart';
import 'package:ventio/models/sale_item.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'marking the same delivery note twice persists one attributable transition',
    () async {
      final store = await support.readyPhase5SqliteStore();
      const productId = 'm01-delivery-product';
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(id: productId, code: 'M01-DLV', stock: 0),
      );
      await store.commerce.createPurchase(
        supplierId: 'm01-delivery-supplier',
        supplierName: 'M01 delivery supplier',
        receiveNow: true,
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        items: const [
          PurchaseItem(
            productId: productId,
            productName: 'Coffee',
            quantity: 5,
            unitCost: 7,
          ),
        ],
      );
      final sale = await store.commerce.createSale(
        customerName: 'M01 delivery customer',
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        items: const [
          SaleItem(
            productId: productId,
            productName: 'Coffee',
            quantity: 2,
            unitPrice: 12,
          ),
        ],
      );
      final note = await store.commerce.createDeliveryNoteFromSale(sale.id);
      final database = SqliteMigrationManager.database!;
      final noteId = [Variable<String>(note.id)];

      Future<Map<String, Object?>> readNote() async {
        final row = await database.customSelect(
          'SELECT sale_id, status, delivered_at, version '
          'FROM delivery_notes WHERE id = ? AND deleted_at = \'\'',
          variables: noteId,
        ).getSingle();
        return row.data;
      }

      Future<List<Map<String, Object?>>> deliveryEvents() async {
        final rows = await database.customSelect(
          "SELECT id, payload_json, store_id, branch_id FROM sync_events "
          "WHERE entity_type = 'delivery_note' AND entity_id = ? "
          "AND operation = 'deliver'",
          variables: noteId,
        ).get();
        return rows.map((row) => row.data).toList();
      }

      final draft = await readNote();
      expect(draft['sale_id'], sale.id);
      expect(draft['status'], 'Draft');
      expect(draft['delivered_at'], isEmpty);
      expect(draft['version'], 1);
      expect(await deliveryEvents(), isEmpty);
      expect(await store.inventory.totalStockFromSqlite(productId), 3);

      await store.commerce.markDeliveryNoteDelivered(note.id);

      final delivered = await readNote();
      expect(delivered['sale_id'], sale.id);
      expect(delivered['status'], 'Delivered');
      expect(DateTime.tryParse(delivered['delivered_at'] as String), isNotNull);
      expect(delivered['version'], 2);
      final events = await deliveryEvents();
      expect(events, hasLength(1));
      expect(events.single['store_id'], store.runtime.identity.storeId);
      expect(events.single['branch_id'], store.runtime.identity.branchId);
      final payload = jsonDecode(events.single['payload_json'] as String)
          as Map<String, dynamic>;
      expect(payload['id'], note.id);
      expect(payload['saleId'], sale.id);
      expect(payload['status'], 'Delivered');
      expect(payload['version'], 2);
      expect(
        DateTime.parse(payload['deliveredAt'] as String).toUtc(),
        DateTime.parse(delivered['delivered_at'] as String).toUtc(),
      );

      await store.commerce.markDeliveryNoteDelivered(note.id);

      expect(await readNote(), delivered);
      expect(await deliveryEvents(), events);
      expect(
        store.commerce.deliveryNotes.singleWhere((row) => row.id == note.id)
            .isDelivered,
        isTrue,
      );
      expect(await store.inventory.totalStockFromSqlite(productId), 3);
    },
  );
}
