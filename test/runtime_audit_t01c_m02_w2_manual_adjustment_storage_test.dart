import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test('M02 manual adjustment persists one exact stock and valuation effect', () async {
    final store = await support.readyPhase5SqliteStore();
    const productId = 'm02-w2-adjustment-product';
    await store.catalog.addOrUpdateProduct(support.phase5Product(
      id: productId,
      code: 'M02-W2-ADJ',
      name: 'Adjustment item',
      stock: 0,
      cost: 4,
    ));
    final warehouse = await store.inventory.createWarehouse(name: 'Adjustment stock');
    const operator = AppUser(
      id: 'm02-w2-adjuster', fullName: 'Adjustment operator',
      username: 'm02-w2-adjuster', passwordHash: '', roleId: 'm02-w2-adjuster',
      extraPermissions: {AppPermission.inventoryCorrectionsManage},
    );
    await store.security.applySessionUser(
      activeUser: operator,
      currentRole: 'Adjustment operator',
      permissions: const {AppPermission.inventoryCorrectionsManage},
      rememberLogin: false,
    );

    expect(store.security.hasPermission(AppPermission.inventoryCorrectionsManage), isTrue);
    await store.inventory.adjustStock(
      productId: productId,
      warehouseId: warehouse.id,
      quantityDelta: 3,
      reason: 'Count correction',
      operationReferenceId: 'm02-w2-adjust-op',
    );
    final db = SqliteMigrationManager.database!;
    final movement = await db.customSelect(
      '''SELECT quantity, unit_cost, movement_group_id FROM stock_movements
         WHERE movement_group_id = ? AND deleted_at = '' ''',
      variables: const [Variable<String>('m02-w2-adjust-op')],
    ).getSingle();
    final batch = await db.customSelect(
      '''SELECT bb.quantity, b.unit_cost FROM inventory_batch_balances bb
         JOIN inventory_batches b ON b.id = bb.batch_id
         WHERE b.source_id = ? AND bb.warehouse_id = ?''',
      variables: [Variable<String>('m02-w2-adjust-op'), Variable<String>(warehouse.id)],
    ).getSingle();
    final journal = await db.customSelect(
      '''SELECT entry.id, line.debit, line.credit FROM journal_entries entry
         JOIN journal_lines line ON line.entry_id = entry.id
         WHERE entry.reference_id = ? AND entry.deleted_at = '' ''',
      variables: const [Variable<String>('m02-w2-adjust-op')],
    ).get();
    expect(movement.read<double>('quantity'), 3);
    expect(movement.read<double>('unit_cost'), 4);
    expect(movement.read<String>('movement_group_id'), 'm02-w2-adjust-op');
    expect(batch.read<double>('quantity'), 3);
    expect(batch.read<double>('unit_cost'), 4);
    expect(journal, hasLength(2));
    expect(journal.fold<double>(0, (sum, row) => sum + row.read<double>('debit')), 12);
    expect(journal.fold<double>(0, (sum, row) => sum + row.read<double>('credit')), 12);
  });
}
