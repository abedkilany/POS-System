import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test('expired stock waste reduces inventory and posts exact expense value',
      () async {
    final store = await support.readyPhase5SqliteStore();
    const productId = 'audit-waste-expired-product';
    await store.catalog.addOrUpdateProduct(
      support.phase5Product(
        id: productId,
        code: 'AUD-WASTE-EXP',
        name: 'Expired tea',
        stock: 0,
        cost: 5,
      ),
    );
    final warehouse = await store.inventory.createWarehouse(
      name: 'Waste audit warehouse',
      code: 'AUD-WASTE',
    );
    await store.inventory.adjustStock(
      productId: productId,
      warehouseId: warehouse.id,
      quantityDelta: 10,
      reason: 'independent waste fixture',
    );

    await store.inventory.recordWasteLoss(
      productId: productId,
      warehouseId: warehouse.id,
      quantity: 3,
      reason: 'expired lot',
      adjustmentCategory: 'expired',
      notes: 'Three units passed their expiry date',
    );

    expect(await store.inventory.totalStockFromSqlite(productId), 7);
    final db = SqliteMigrationManager.database!;
    final movementRows = await db.customSelect(
      '''
      SELECT movement_type, quantity, unit_cost, warehouse_id, reason,
             adjustment_category
      FROM stock_movements
      WHERE product_id = ? AND movement_type = 'waste' AND deleted_at = ''
      ''',
      variables: const <Variable<Object>>[Variable<String>(productId)],
    ).get();
    expect(movementRows, hasLength(1));
    expect(movementRows.single.data, {
      'movement_type': 'waste',
      'quantity': -3.0,
      'unit_cost': 5.0,
      'warehouse_id': warehouse.id,
      'reason': 'expired lot',
      'adjustment_category': 'expired',
    });

    final expiryAccount =
        await AccountingService.resolveAccountRole('inventory_expiry');
    final inventoryAccount =
        await AccountingService.resolveAccountRole('inventory_merchandise');
    final journalRows = await db.customSelect(
      '''
      SELECT jl.account_id, jl.debit, jl.credit
      FROM journal_entries je
      JOIN journal_lines jl ON jl.entry_id = je.id
      WHERE je.reference_type = 'inventory_waste'
        AND je.status = 'posted' AND je.deleted_at = ''
      ''',
    ).get();
    expect(
      journalRows.map((row) => (
            row.read<String>('account_id'),
            row.read<double>('debit'),
            row.read<double>('credit'),
          )),
      unorderedEquals([
        (expiryAccount, 15.0, 0.0),
        (inventoryAccount, 0.0, 15.0),
      ]),
    );
  });
}
