import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/models/manufacturing.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

const _rawProductId = 'audit-w3-rpt014-boundary-raw';
const _outputProductId = 'audit-w3-rpt014-boundary-output';

Future<String> _persistedStatus(String orderId) async {
  final row = await SqliteMigrationManager.database!.customSelect(
    'SELECT status FROM manufacturing_orders WHERE id = ? AND deleted_at = \'\'',
    variables: <Variable<Object>>[Variable<String>(orderId)],
  ).getSingle();
  return row.read<String>('status');
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  // AUD-T01C-M01-W3-RPT014-INVALID-BOUNDARY.
  test(
    'manufacturing cost report excludes in-progress orders and includes completed orders',
    () async {
      final store = await support.readyPhase5SqliteStore();
      await store.catalog.addOrUpdateProduct(support.phase5Product(
        id: _rawProductId,
        code: 'AUD-W3-RPT014-BOUNDARY-RAW',
        name: 'RPT014 boundary raw input',
        stock: 0,
        cost: 3,
      ));
      await store.catalog.addOrUpdateProduct(support.phase5Product(
        id: _outputProductId,
        code: 'AUD-W3-RPT014-BOUNDARY-OUTPUT',
        name: 'RPT014 boundary finished output',
        stock: 0,
        cost: 0,
      ));
      final rawWarehouse = await store.inventory.createWarehouse(
        name: 'RPT014 boundary raw warehouse',
        code: 'AUD-W3-RPT014-BOUNDARY-RAW-WH',
      );
      final finishedWarehouse = await store.inventory.createWarehouse(
        name: 'RPT014 boundary finished warehouse',
        code: 'AUD-W3-RPT014-BOUNDARY-FIN-WH',
      );
      await store.inventory.adjustStock(
        productId: _rawProductId,
        warehouseId: rawWarehouse.id,
        quantityDelta: 12,
        reason: 'RPT014 boundary fixture stock',
      );
      final bom = await store.inventory.createBillOfMaterials(
        name: 'RPT014 status-boundary BOM',
        outputProductId: _outputProductId,
        outputQuantity: 1,
        components: const <BillOfMaterialsLine>[
          BillOfMaterialsLine(
            productId: _rawProductId,
            productName: 'RPT014 boundary raw input',
            quantity: 3,
            unitCost: 3,
          ),
        ],
      );
      final inProgress = await store.inventory.startManufacturingOrder(
        bomId: bom.id,
        quantity: 1,
        rawMaterialsWarehouseId: rawWarehouse.id,
        finishedGoodsWarehouseId: finishedWarehouse.id,
      );
      final completedStart = await store.inventory.startManufacturingOrder(
        bomId: bom.id,
        quantity: 1,
        rawMaterialsWarehouseId: rawWarehouse.id,
        finishedGoodsWarehouseId: finishedWarehouse.id,
      );
      final completed = await store.inventory.finishManufacturingOrder(
        orderId: completedStart.id,
        actualQuantity: 1,
        actualConsumedQuantities: const <String, double>{
          _rawProductId: 3,
        },
      );

      expect(await _persistedStatus(inProgress.id), 'in_progress');
      expect(await _persistedStatus(completed.id), 'completed');
      final rows = await AccountingService.manufacturingOrderCostReport();
      expect(rows.map((row) => row.orderId), contains(completed.id));
      expect(rows.map((row) => row.orderId), isNot(contains(inProgress.id)));
      expect(await _persistedStatus(inProgress.id), 'in_progress');
      expect(await _persistedStatus(completed.id), 'completed');
    },
  );
}
