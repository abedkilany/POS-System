import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/manufacturing.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

const _rawId = 'm02-w3-mfg-waste-raw';
const _outputId = 'm02-w3-mfg-waste-output';

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test('M02-W3 negative manufacturing waste leaves the open order unchanged', () async {
    final store = await support.readyPhase5SqliteStore();
    await store.catalog.addOrUpdateProduct(support.phase5Product(
      id: _rawId,
      name: 'M02 W3 raw input',
      code: 'M02-W3-WASTE-RAW',
      cost: 7,
      stock: 0,
    ));
    await store.catalog.addOrUpdateProduct(support.phase5Product(
      id: _outputId,
      name: 'M02 W3 finished item',
      code: 'M02-W3-WASTE-OUT',
      cost: 0,
      stock: 0,
    ));
    final raw = await store.inventory.createWarehouse(name: 'M02 W3 waste input');
    final finished = await store.inventory.createWarehouse(name: 'M02 W3 waste output');
    await store.inventory.adjustStock(
      productId: _rawId,
      warehouseId: raw.id,
      quantityDelta: 10,
      reason: 'Seed known raw material for boundary case',
    );
    final bom = await store.inventory.createBillOfMaterials(
      name: 'M02 W3 waste recipe',
      outputProductId: _outputId,
      outputQuantity: 2,
      components: const [
        BillOfMaterialsLine(
          productId: _rawId,
          productName: 'M02 W3 raw input',
          quantity: 3,
          unitCost: 7,
        ),
      ],
    );
    final order = await store.inventory.startManufacturingOrder(
      bomId: bom.id,
      quantity: 4,
      rawMaterialsWarehouseId: raw.id,
      finishedGoodsWarehouseId: finished.id,
    );
    final db = SqliteMigrationManager.database!;
    final eventsBefore = store.sync.changes
        .where((event) => event.entityType == 'manufacturing_order' && event.entityId == order.id)
        .map((event) => (event.operation, event.payload))
        .toList();

    await expectLater(
      store.inventory.finishManufacturingOrder(
        orderId: order.id,
        actualQuantity: 4,
        wasteQuantities: const {_rawId: -1},
      ),
      throwsA(isA<ArgumentError>().having(
        (error) => error.message,
        'message',
        'Manufacturing waste must be between zero and actual consumption for M02 W3 raw input.',
      )),
    );

    final persisted = await db.customSelect(
      'SELECT status FROM manufacturing_orders WHERE id = ?',
      variables: [Variable<String>(order.id)],
    ).getSingle();
    expect(persisted.read<String>('status'), 'in_progress');
    expect(await store.inventory.totalStockFromSqlite(_rawId), 10);
    expect(await store.inventory.totalStockFromSqlite(_outputId), 0);
    expect(await db.customSelect(
      'SELECT id FROM stock_movements WHERE reference_id = ?',
      variables: [Variable<String>(order.id)],
    ).get(), isEmpty);
    expect(await db.customSelect(
      'SELECT id FROM journal_entries WHERE reference_id = ?',
      variables: [Variable<String>(order.id)],
    ).get(), isEmpty);
    final eventsAfter = store.sync.changes
        .where((event) => event.entityType == 'manufacturing_order' && event.entityId == order.id)
        .map((event) => (event.operation, event.payload))
        .toList();
    expect(eventsAfter, orderedEquals(eventsBefore));
  });
}
