import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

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

  test('waste rejects unauthorized and zero-quantity requests without effects',
      () async {
    final store = await support.readyPhase5SqliteStore();
    const productId = 'audit-waste-rejection-product';
    await store.catalog.addOrUpdateProduct(
      support.phase5Product(
        id: productId,
        code: 'AUD-WASTE-REJ',
        name: 'Packaged rice',
        stock: 0,
        cost: 4,
      ),
    );
    final warehouse = await store.inventory.createWarehouse(
      name: 'Waste rejection warehouse',
      code: 'AUD-WASTE-REJ',
    );
    await store.inventory.adjustStock(
      productId: productId,
      warehouseId: warehouse.id,
      quantityDelta: 10,
      reason: 'independent rejection fixture',
    );

    await store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'audit-waste-viewer',
        fullName: 'Waste viewer',
        username: 'audit-waste-viewer',
        passwordHash: '',
        roleId: 'audit-waste-no-role',
      ),
      currentRole: 'audit-waste-no-role',
      permissions: const <String>{},
      rememberLogin: false,
    );
    await expectLater(
      store.inventory.recordWasteLoss(
        productId: productId,
        warehouseId: warehouse.id,
        quantity: 3,
        reason: 'unauthorized loss',
      ),
      throwsStateError,
    );

    await store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'audit-waste-manager',
        fullName: 'Waste manager',
        username: 'audit-waste-manager',
        passwordHash: '',
        roleId: 'audit-waste-manager-role',
      ),
      currentRole: 'audit-waste-manager-role',
      permissions: const <String>{AppPermission.inventoryWasteManage},
      rememberLogin: false,
    );
    await expectLater(
      store.inventory.recordWasteLoss(
        productId: productId,
        warehouseId: warehouse.id,
        quantity: 0,
        reason: 'zero quantity',
      ),
      throwsArgumentError,
    );

    expect(await store.inventory.totalStockFromSqlite(productId), 10);
    final db = SqliteMigrationManager.database!;
    final movementCount = await db.customSelect(
      "SELECT COUNT(*) AS n FROM stock_movements WHERE product_id = ? AND movement_type = 'waste'",
      variables: const <Variable<Object>>[Variable<String>(productId)],
    ).getSingle();
    expect((movementCount.data['n'] as num).toInt(), 0);
    final journalCount = await db.customSelect(
      "SELECT COUNT(*) AS n FROM journal_entries WHERE reference_type = 'inventory_waste'",
    ).getSingle();
    expect((journalCount.data['n'] as num).toInt(), 0);
  });

  test('waste reversal restores stock and posts one exact journal reversal',
      () async {
    final store = await support.readyPhase5SqliteStore();
    const productId = 'audit-waste-reversal-product';
    await store.catalog.addOrUpdateProduct(
      support.phase5Product(
        id: productId,
        code: 'AUD-WASTE-REV',
        name: 'Cracked jars',
        stock: 0,
        cost: 6,
      ),
    );
    final warehouse = await store.inventory.createWarehouse(
      name: 'Waste reversal warehouse',
      code: 'AUD-WASTE-REV',
    );
    await store.inventory.adjustStock(
      productId: productId,
      warehouseId: warehouse.id,
      quantityDelta: 5,
      reason: 'independent reversal fixture',
    );
    await store.inventory.recordWasteLoss(
      productId: productId,
      warehouseId: warehouse.id,
      quantity: 2,
      reason: 'two cracked jars',
    );
    final original = store.inventory.stockMovements.singleWhere(
      (movement) => movement.productId == productId && movement.type == 'waste',
    );

    await store.inventory.reverseWasteLossGroup(original.id);

    expect(await store.inventory.totalStockFromSqlite(productId), 5);
    final db = SqliteMigrationManager.database!;
    final movementRows = await db.customSelect(
      '''
      SELECT movement_type, quantity, reversal_of_movement_id
      FROM stock_movements
      WHERE product_id = ? AND deleted_at = ''
        AND movement_type IN ('waste', 'waste_reversal')
      ORDER BY movement_type
      ''',
      variables: const <Variable<Object>>[Variable<String>(productId)],
    ).get();
    expect(
      movementRows.map((row) => (
            row.read<String>('movement_type'),
            row.read<double>('quantity'),
            row.read<String>('reversal_of_movement_id'),
          )),
      unorderedEquals([
        ('waste', -2.0, ''),
        ('waste_reversal', 2.0, original.id),
      ]),
    );

    final expenseAccount =
        await AccountingService.resolveAccountRole('inventory_damage');
    final inventoryAccount =
        await AccountingService.resolveAccountRole('inventory_merchandise');
    final journalRows = await db.customSelect(
      '''
      SELECT je.reference_type, jl.account_id, jl.debit, jl.credit
      FROM journal_entries je
      JOIN journal_lines jl ON jl.entry_id = je.id
      WHERE je.reference_id = ? AND je.status = 'posted' AND je.deleted_at = ''
      ''',
      variables: <Variable<Object>>[Variable<String>(original.referenceId)],
    ).get();
    expect(
      journalRows.map((row) => (
            row.read<String>('reference_type'),
            row.read<String>('account_id'),
            row.read<double>('debit'),
            row.read<double>('credit'),
          )),
      unorderedEquals([
        ('inventory_waste', expenseAccount, 12.0, 0.0),
        ('inventory_waste', inventoryAccount, 0.0, 12.0),
        ('inventory_waste_reversal', expenseAccount, 0.0, 12.0),
        ('inventory_waste_reversal', inventoryAccount, 12.0, 0.0),
      ]),
    );

    await expectLater(
      store.inventory.reverseWasteLossGroup(original.id),
      throwsStateError,
    );
    expect(await store.inventory.totalStockFromSqlite(productId), 5);
    expect(
      store.inventory.stockMovements.where(
        (movement) => movement.reversalOfMovementId == original.id,
      ),
      hasLength(1),
    );
  });
}
