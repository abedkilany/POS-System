import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/manufacturing.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Future<({
  String rawProductId,
  String outputProductId,
  String rawWarehouseId,
  String finishedWarehouseId,
  BillOfMaterials bom,
})> _createManufacturingFixture({
  required AppStore store,
  required String suffix,
}) async {
  final rawProductId = 'audit-mfg-r13-raw-$suffix';
  final outputProductId = 'audit-mfg-r13-output-$suffix';
  await store.catalog.addOrUpdateProduct(support.phase5Product(
    id: rawProductId,
    code: 'R13-R-$suffix',
    name: 'R13 raw $suffix',
    stock: 0,
    cost: 2,
  ));
  await store.catalog.addOrUpdateProduct(support.phase5Product(
    id: outputProductId,
    code: 'R13-O-$suffix',
    name: 'R13 output $suffix',
    stock: 0,
    cost: 0,
  ));
  final rawWarehouse = await store.inventory.createWarehouse(
    name: 'R13 raw warehouse $suffix',
    code: 'R13R-$suffix',
  );
  await Future<void>.delayed(const Duration(milliseconds: 1));
  final finishedWarehouse = await store.inventory.createWarehouse(
    name: 'R13 finished warehouse $suffix',
    code: 'R13F-$suffix',
  );
  await store.inventory.adjustStock(
    productId: rawProductId,
    warehouseId: rawWarehouse.id,
    quantityDelta: 10,
    reason: 'R13 isolated manufacturing fixture',
  );
  final bom = await store.inventory.createBillOfMaterials(
    name: 'R13 BOM $suffix',
    outputProductId: outputProductId,
    outputQuantity: 1,
    components: <BillOfMaterialsLine>[
      BillOfMaterialsLine(
        productId: rawProductId,
        productName: 'R13 raw $suffix',
        quantity: 2,
      ),
    ],
  );
  return (
    rawProductId: rawProductId,
    outputProductId: outputProductId,
    rawWarehouseId: rawWarehouse.id,
    finishedWarehouseId: finishedWarehouse.id,
    bom: bom,
  );
}

Future<void> _ignoreManufacturingFailure(
  Future<ManufacturingOrder> operation,
) async {
  try {
    await operation;
  } catch (_) {
    // Final assertions use persisted business and accounting state.
  }
}

Future<int> _countByReference(
  VentioDriftDatabase database,
  String sql,
  String referenceId,
) async {
  final row = await database.customSelect(
    sql,
    variables: <Variable<Object>>[Variable<String>(referenceId)],
  ).getSingle();
  return (row.data['c'] as num?)?.toInt() ?? 0;
}

void main() {
  group('R13 manufacturing completion safeguards', () {
    tearDown(support.shutdownPhase5SqliteStoreForTesting);

    test(
      'BOM creation rejects zero, negative and non-finite component quantities',
      () async {
        final store = await support.readyPhase5SqliteStore();
        final database = SqliteMigrationManager.database!;
        await store.catalog.addOrUpdateProduct(support.phase5Product(
          id: 'audit-mfg-r13-validation-raw',
          code: 'R13-VALID-RAW',
          stock: 0,
          cost: 2,
        ));
        await store.catalog.addOrUpdateProduct(support.phase5Product(
          id: 'audit-mfg-r13-validation-output',
          code: 'R13-VALID-OUT',
          stock: 0,
          cost: 0,
        ));
        final preservedBom = await store.inventory.createBillOfMaterials(
          name: 'R13 valid BOM preserved across invalid requests',
          outputProductId: 'audit-mfg-r13-validation-output',
          outputQuantity: 2,
          components: const <BillOfMaterialsLine>[
            BillOfMaterialsLine(
              productId: 'audit-mfg-r13-validation-raw',
              productName: 'R13 validation raw',
              quantity: 3,
            ),
          ],
        );
        final initialBomCount = store.inventory.billsOfMaterials.length;
        final database = SqliteMigrationManager.database!;
        final initialSyncCount = await database.customSelect(
          "SELECT COUNT(*) AS c FROM sync_events "
          "WHERE entity_type = 'bill_of_materials'",
        ).getSingle();
        final initialSyncRows = (initialSyncCount.data['c'] as num).toInt();

        for (final quantity in <double>[
          0,
          -1,
          double.nan,
          double.infinity,
          double.negativeInfinity,
        ]) {
          await expectLater(
            store.inventory.createBillOfMaterials(
              name: 'R13 invalid quantity ${quantity.toString()}',
              outputProductId: 'audit-mfg-r13-validation-output',
              outputQuantity: 1,
              components: <BillOfMaterialsLine>[
                BillOfMaterialsLine(
                  productId: 'audit-mfg-r13-validation-raw',
                  productName: 'R13 validation raw',
                  quantity: quantity,
                ),
              ],
            ),
            throwsA(isA<ArgumentError>()),
            reason: 'Component quantity $quantity must fail domain validation.',
          );
        }

        for (final outputQuantity in <double>[
          0,
          -1,
          double.nan,
          double.infinity,
          double.negativeInfinity,
        ]) {
          await expectLater(
            store.inventory.createBillOfMaterials(
              name: 'R13 invalid output quantity ${outputQuantity.toString()}',
              outputProductId: 'audit-mfg-r13-validation-output',
              outputQuantity: outputQuantity,
              components: const <BillOfMaterialsLine>[
                BillOfMaterialsLine(
                  productId: 'audit-mfg-r13-validation-raw',
                  productName: 'R13 validation raw',
                  quantity: 1,
                ),
              ],
            ),
            throwsA(isA<ArgumentError>()),
            reason:
                'Output quantity $outputQuantity must fail domain validation.',
          );
        }

        expect(store.inventory.billsOfMaterials, hasLength(initialBomCount));
        expect(
          store.inventory.billsOfMaterials
              .singleWhere((bom) => bom.id == preservedBom.id)
              .toJson(),
          preservedBom.toJson(),
        );
        final persistedCount = await database.customSelect(
          "SELECT COUNT(*) AS c FROM bill_of_materials WHERE deleted_at = ''",
        ).getSingle();
        expect(
          (persistedCount.data['c'] as num?)?.toInt() ?? 0,
          initialBomCount,
        );
        final persistedPreservedBom = await database.customSelect(
          'SELECT output_quantity FROM bill_of_materials WHERE id = ?',
          variables: <Variable<Object>>[Variable<String>(preservedBom.id)],
        ).getSingle();
        expect(
          (persistedPreservedBom.data['output_quantity'] as num).toDouble(),
          2,
        );
        final finalSyncCount = await database.customSelect(
          "SELECT COUNT(*) AS c FROM sync_events "
          "WHERE entity_type = 'bill_of_materials'",
        ).getSingle();
        expect((finalSyncCount.data['c'] as num).toInt(), initialSyncRows);
      },
    );

    test(
      'concurrent finish requests for one order create one material output and journal set',
      () async {
        final store = await support.readyPhase5SqliteStore();
        final database = SqliteMigrationManager.database!;
        final fixture = await _createManufacturingFixture(
          store: store,
          suffix: 'finish-race',
        );
        final started = await store.inventory.startManufacturingOrder(
          bomId: fixture.bom.id,
          quantity: 1,
          rawMaterialsWarehouseId: fixture.rawWarehouseId,
          finishedGoodsWarehouseId: fixture.finishedWarehouseId,
        );

        await Future.wait<void>(<Future<void>>[
          _ignoreManufacturingFailure(
            store.inventory.finishManufacturingOrder(
              orderId: started.id,
              actualQuantity: 1,
            ),
          ),
          _ignoreManufacturingFailure(
            store.inventory.finishManufacturingOrder(
              orderId: started.id,
              actualQuantity: 1,
            ),
          ),
        ]);

        final persistedOrders =
            await BusinessSqliteStore.readManufacturingOrders(database);
        final completed = persistedOrders.singleWhere(
          (item) => item.id == started.id,
        );
        expect(completed.status, 'completed');
        expect(completed.actualOutputQuantity, 1);
        expect(completed.totalMaterialCost, closeTo(4, 0.000001));
        expect(completed.journalEntryId, isNotEmpty);

        expect(
          await support.sqliteWarehouseQuantity(
            productId: fixture.rawProductId,
            warehouseId: fixture.rawWarehouseId,
            storeId: store.runtime.identity.storeId,
          ),
          8,
        );
        expect(
          await support.sqliteWarehouseQuantity(
            productId: fixture.outputProductId,
            warehouseId: fixture.finishedWarehouseId,
            storeId: store.runtime.identity.storeId,
          ),
          1,
        );

        final movementSummary = await database.customSelect(
          '''
          SELECT COUNT(*) AS c,
                 SUM(CASE WHEN movement_type = 'manufacturing_consume'
                          THEN quantity ELSE 0 END) AS consumed,
                 SUM(CASE WHEN movement_type = 'manufacturing_produce'
                          THEN quantity ELSE 0 END) AS produced
          FROM stock_movements
          WHERE movement_group_id = ? AND deleted_at = ''
            AND movement_type IN ('manufacturing_consume',
                                  'manufacturing_produce')
          ''',
          variables: <Variable<Object>>[Variable<String>(started.id)],
        ).getSingle();
        expect((movementSummary.data['c'] as num?)?.toInt(), 2);
        expect(
          (movementSummary.data['consumed'] as num?)?.toDouble(),
          -2,
        );
        expect(
          (movementSummary.data['produced'] as num?)?.toDouble(),
          1,
        );
        expect(
          await _countByReference(
            database,
            '''
            SELECT COUNT(*) AS c
            FROM journal_entries
            WHERE reference_type = 'manufacturing_order'
              AND reference_id = ? AND status = 'posted' AND deleted_at = ''
            ''',
            started.id,
          ),
          1,
        );

        final rawInventory =
            await AccountingService.resolveAccountRole('inventory_raw');
        final workInProgress =
            await AccountingService.resolveAccountRole('inventory_wip');
        final finishedInventory =
            await AccountingService.resolveAccountRole('inventory_finished');
        final journalLines = await database.customSelect(
          '''
          SELECT jl.account_id, jl.debit, jl.credit
          FROM journal_lines jl
          INNER JOIN journal_entries je ON je.id = jl.entry_id
          WHERE je.reference_type = 'manufacturing_order'
            AND je.reference_id = ? AND je.status = 'posted'
            AND je.deleted_at = ''
          ''',
          variables: <Variable<Object>>[Variable<String>(started.id)],
        ).get();
        expect(journalLines, hasLength(4));
        final totalDebits = journalLines.fold<double>(
          0,
          (sum, row) => sum + (row.data['debit'] as num? ?? 0).toDouble(),
        );
        final totalCredits = journalLines.fold<double>(
          0,
          (sum, row) => sum + (row.data['credit'] as num? ?? 0).toDouble(),
        );
        expect(totalDebits, closeTo(8, 0.000001));
        expect(totalCredits, closeTo(8, 0.000001));
        double debitFor(String accountId) => journalLines
            .where((row) => row.data['account_id'] == accountId)
            .fold<double>(
              0,
              (sum, row) =>
                  sum + (row.data['debit'] as num? ?? 0).toDouble(),
            );
        double creditFor(String accountId) => journalLines
            .where((row) => row.data['account_id'] == accountId)
            .fold<double>(
              0,
              (sum, row) =>
                  sum + (row.data['credit'] as num? ?? 0).toDouble(),
            );
        expect(debitFor(workInProgress), closeTo(4, 0.000001));
        expect(creditFor(workInProgress), closeTo(4, 0.000001));
        expect(creditFor(rawInventory), closeTo(4, 0.000001));
        expect(debitFor(finishedInventory), closeTo(4, 0.000001));
      },
    );
  });
}
