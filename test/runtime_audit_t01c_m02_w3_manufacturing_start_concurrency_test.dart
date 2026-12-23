import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/manufacturing.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

const _rawId = 'm02-w3-mfg-raw';
const _outputId = 'm02-w3-mfg-output';

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test('M02-W3 overlapping manufacturing starts preserve both independent orders', () async {
    final store = await support.readyPhase5SqliteStore();
    await store.catalog.addOrUpdateProduct(support.phase5Product(
      id: _rawId,
      name: 'M02 W3 raw input',
      code: 'M02-W3-RAW',
      cost: 3,
      stock: 0,
    ));
    await store.catalog.addOrUpdateProduct(support.phase5Product(
      id: _outputId,
      name: 'M02 W3 finished item',
      code: 'M02-W3-OUT',
      cost: 0,
      stock: 0,
    ));
    final bom = await store.inventory.createBillOfMaterials(
      name: 'M02 W3 one input recipe',
      outputProductId: _outputId,
      outputQuantity: 1,
      components: const [
        BillOfMaterialsLine(
          productId: _rawId,
          productName: 'M02 W3 raw input',
          quantity: 2,
          unitCost: 3,
        ),
      ],
    );
    final raw = await store.inventory.createWarehouse(name: 'M02 W3 raw warehouse');
    final finished = await store.inventory.createWarehouse(name: 'M02 W3 finished warehouse');
    final db = SqliteMigrationManager.database!;

    Future<ManufacturingOrder> start(String notes, double quantity) =>
        store.inventory.startManufacturingOrder(
          bomId: bom.id,
          quantity: quantity,
          rawMaterialsWarehouseId: raw.id,
          finishedGoodsWarehouseId: finished.id,
          notes: notes,
        );

    final started = await Future.wait([
      start('first concurrent start', 2),
      start('second concurrent start', 5),
    ]);

    expect(started.map((order) => order.id).toSet(), hasLength(2));
    final durable = await BusinessSqliteStore.readManufacturingOrders(db);
    final observed = durable.where((order) => started.any((item) => item.id == order.id)).toList();
    expect(observed, hasLength(2));
    expect(
      observed.map((order) => (order.quantity, order.notes, order.status)).toSet(),
      {
        (2.0, 'first concurrent start', 'in_progress'),
        (5.0, 'second concurrent start', 'in_progress'),
      },
    );

    final events = await db.customSelect(
      '''
      SELECT entity_id, payload_json FROM sync_events
      WHERE entity_type = 'manufacturing_order' AND operation = 'create'
      ''',
    ).get();
    final relevantEvents = events.where((event) =>
        started.any((order) => order.id == event.read<String>('entity_id'))).toList();
    expect(relevantEvents, hasLength(2));
    final eventPayloads = relevantEvents.map((event) =>
        jsonDecode(event.read<String>('payload_json')) as Map<String, dynamic>);
    expect(
      eventPayloads.map((payload) =>
          (payload['quantity'] as num, payload['notes'] as String, payload['status'] as String)).toSet(),
      {
        (2, 'first concurrent start', 'in_progress'),
        (5, 'second concurrent start', 'in_progress'),
      },
    );
  });
}
