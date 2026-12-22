import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/manufacturing.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  // AUD-T01C-W13-MFG-001-RETRY_IDEMPOTENCY
  test('retrying the same BOM create request returns the same recipe without duplication',
      () async {
    final store = await support.readyPhase5SqliteStore();
    await store.catalog.addOrUpdateProduct(support.phase5Product(
      id: 'w13-retry-bom-raw',
      code: 'W13-RETRY-BOM-RAW',
      name: 'W13 retry raw',
      stock: 0,
      cost: 3,
    ));
    await store.catalog.addOrUpdateProduct(support.phase5Product(
      id: 'w13-retry-bom-output',
      code: 'W13-RETRY-BOM-OUTPUT',
      name: 'W13 retry output',
      stock: 0,
      cost: 0,
    ));

    Future<BillOfMaterials> createSameRequest() =>
        store.inventory.createBillOfMaterials(
          name: 'W13 replayed recipe request',
          outputProductId: 'w13-retry-bom-output',
          outputQuantity: 2,
          components: const <BillOfMaterialsLine>[
            BillOfMaterialsLine(
              productId: 'w13-retry-bom-raw',
              productName: 'W13 retry raw',
              quantity: 4,
              unitCost: 3,
            ),
          ],
        );

    final firstAttempt = await createSameRequest();
    final replay = await createSameRequest();
    // A transport retry represents the same user create action and must not
    // create a second recipe with a different durable identity.
    expect(replay.id, firstAttempt.id);
    expect(
      store.inventory.billsOfMaterials.where(
        (item) => item.name == 'W13 replayed recipe request' && !item.isDeleted,
      ),
      hasLength(1),
    );
  });

  // AUD-T01C-W13-MFG-005-RETRY_IDEMPOTENCY
  test('retrying the same manufacturing start request returns one draft order',
      () async {
    final store = await support.readyPhase5SqliteStore();
    await store.catalog.addOrUpdateProduct(support.phase5Product(
      id: 'w13-retry-start-raw',
      code: 'W13-RETRY-START-RAW',
      name: 'W13 start raw',
      stock: 0,
      cost: 3,
    ));
    await store.catalog.addOrUpdateProduct(support.phase5Product(
      id: 'w13-retry-start-output',
      code: 'W13-RETRY-START-OUTPUT',
      name: 'W13 start output',
      stock: 0,
      cost: 0,
    ));
    final raw = await store.inventory.createWarehouse(name: 'W13 start raw warehouse');
    final finished = await store.inventory.createWarehouse(name: 'W13 start output warehouse');
    final bom = await store.inventory.createBillOfMaterials(
      name: 'W13 start retry recipe',
      outputProductId: 'w13-retry-start-output',
      outputQuantity: 1,
      components: const <BillOfMaterialsLine>[
        BillOfMaterialsLine(
          productId: 'w13-retry-start-raw',
          productName: 'W13 start raw',
          quantity: 2,
          unitCost: 3,
        ),
      ],
    );
    Future<ManufacturingOrder> startSameRequest() =>
        store.inventory.startManufacturingOrder(
          bomId: bom.id,
          quantity: 3,
          rawMaterialsWarehouseId: raw.id,
          rawMaterialsWarehouseName: raw.name,
          finishedGoodsWarehouseId: finished.id,
          finishedGoodsWarehouseName: finished.name,
          notes: 'same start request replay',
        );

    final firstAttempt = await startSameRequest();
    final replay = await startSameRequest();
    expect(replay.id, firstAttempt.id);
    expect(
      store.inventory.manufacturingOrders.where(
        (item) => item.bomId == bom.id && item.notes == 'same start request replay',
      ),
      hasLength(1),
    );
  });
}
