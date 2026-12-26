import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/manufacturing.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test('replaying the same recipe edit keeps one durable update event',
      () async {
    final store = await support.readyPhase5SqliteStore();
    await store.catalog.addOrUpdateProduct(
      support.phase5Product(
        id: 'm02-manager-retry-raw',
        code: 'M02-MGR-RAW',
        name: 'M02 manager raw material',
        stock: 0,
        cost: 4,
      ),
    );
    await store.catalog.addOrUpdateProduct(
      support.phase5Product(
        id: 'm02-manager-retry-output',
        code: 'M02-MGR-OUT',
        name: 'M02 manager finished good',
        stock: 0,
        cost: 0,
      ),
    );
    final bom = await store.inventory.createBillOfMaterials(
      name: 'M02 manager recipe',
      outputProductId: 'm02-manager-retry-output',
      outputQuantity: 4,
      components: const <BillOfMaterialsLine>[
        BillOfMaterialsLine(
          productId: 'm02-manager-retry-raw',
          productName: 'untrusted name',
          quantity: 5,
          unitCost: 999,
        ),
      ],
    );
    final database = SqliteMigrationManager.database!;

    Future<void> replay() async {
      await store.inventory.updateBillOfMaterials(
          id: bom.id,
          name: 'M02 manager recipe revised',
          outputProductId: 'm02-manager-retry-output',
          outputQuantity: 4,
          components: const <BillOfMaterialsLine>[
            BillOfMaterialsLine(
              productId: 'm02-manager-retry-raw',
              productName: 'different untrusted name',
              quantity: 5,
              unitCost: 999,
            ),
          ],
      );
    }

    await replay();
    await replay();

    final durable = await database.customSelect(
      'SELECT name, output_quantity, payload_json FROM bill_of_materials '
      'WHERE id = ?',
      variables: <Variable<Object>>[Variable<String>(bom.id)],
    ).getSingle();
    expect(durable.data['name'], 'M02 manager recipe revised');
    expect(durable.data['output_quantity'], 4);
    final payload = jsonDecode(durable.read<String>('payload_json'))
        as Map<String, dynamic>;
    expect(payload['id'], bom.id);
    expect(payload['name'], 'M02 manager recipe revised');
    final events = await database.customSelect(
      "SELECT payload_json FROM sync_events "
      "WHERE entity_type = 'bill_of_materials' AND entity_id = ? "
      "AND operation = 'update'",
      variables: <Variable<Object>>[Variable<String>(bom.id)],
    ).get();
    // The central retry oracle defines one durable event for this same-intent
    // replay, even though the current implementation records each call.
    expect(events, hasLength(1));
    final eventPayload = jsonDecode(events.single.read<String>('payload_json'))
        as Map<String, dynamic>;
    expect(eventPayload['id'], bom.id);
    expect(eventPayload['name'], 'M02 manager recipe revised');
    expect(eventPayload['outputQuantity'], 4);
  });
}
