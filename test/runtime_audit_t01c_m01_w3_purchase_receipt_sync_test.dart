import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/models/purchase_item.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  test('purchase receipt persists its receive sync event with line state',
      () async {
    final store = await support.readyPhase5SqliteStore();
    addTearDown(support.shutdownPhase5SqliteStoreForTesting);
    final database = SqliteMigrationManager.database!;
    const productId = 'm01-w3-pur005-sync-product';
    await store.catalog.addOrUpdateProduct(
      support.phase5Product(
        id: productId,
        code: 'M01-W3-PUR005-SYNC',
        name: 'Receipt sync item',
        stock: 0,
        price: 16,
        cost: 5,
      ),
    );
    final draft = await store.commerce.createPurchase(
      supplierId: 'm01-w3-pur005-sync-supplier',
      supplierName: 'Receipt sync supplier',
      items: const <PurchaseItem>[
        PurchaseItem(
          productId: productId,
          productName: 'Receipt sync item',
          quantity: 3,
          unitCost: 5,
        ),
      ],
      receiveNow: false,
      paymentStatus: 'credit',
      paymentMethod: 'Credit',
    );

    await store.commerce.receivePurchase(draft.id);

    final events = await database.customSelect(
      "SELECT entity_type, entity_id, operation, payload_json, is_synced, sequence "
      "FROM sync_events WHERE entity_type = 'purchase' AND entity_id = ? "
      "AND operation = 'receive'",
      variables: <Variable<Object>>[Variable<String>(draft.id)],
    ).get();
    final movement = await database.customSelect(
      "SELECT id, product_id, quantity, unit_cost, movement_type "
      "FROM stock_movements WHERE reference_id = ? AND deleted_at = ''",
      variables: <Variable<Object>>[Variable<String>(draft.id)],
    ).getSingle();
    expect(events, hasLength(1));
    final event = events.single;
    expect(event.read<String>('entity_type'), 'purchase');
    expect(event.read<String>('entity_id'), draft.id);
    expect(event.read<String>('operation'), 'receive');
    expect(event.read<int>('is_synced'), 0);
    expect(event.read<int>('sequence'), greaterThan(0));
    final payload = jsonDecode(event.read<String>('payload_json'))
        as Map<String, dynamic>;
    expect(payload['status'], 'Received');
    final payloadItems = payload['items'] as List<dynamic>;
    expect(payloadItems, hasLength(1));
    expect(payloadItems.single['productId'], productId);
    expect(payloadItems.single['quantity'], 3);
    expect(payloadItems.single['unitCost'], 5);
    expect(movement.read<String>('product_id'), productId);
    expect(movement.read<double>('quantity'), 3);
    expect(movement.read<double>('unit_cost'), 5);
    expect(movement.read<String>('movement_type'), 'purchase_receive');
  });
}
