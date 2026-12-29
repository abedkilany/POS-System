import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/repositories/inventory_reconciliation_repository.dart';
import 'package:ventio/core/repositories/warehouse_inventory_repository.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';

Future<VentioDriftDatabase> _openLegacyDatabase({File? file}) async {
  final db = VentioDriftDatabase(
    file == null ? NativeDatabase.memory() : NativeDatabase(file),
  );
  await db.initializeFoundation();
  await db.customStatement(
    'ALTER TABLE products ADD COLUMN stock REAL NOT NULL DEFAULT 0',
  );
  return db;
}

Future<void> _insertLegacyProduct(
  VentioDriftDatabase db, {
  required String id,
  required double stock,
}) async {
  await db.customInsert(
    '''
    INSERT INTO products
      (id, entity_type, created_at, updated_at, deleted_at, device_id,
       sync_status, store_id, branch_id, version, last_modified_by_device_id,
       sort_index, name, stock)
    VALUES (?, 'product', ?, ?, '', '', 'synced', ?, 'main', 1, '', 0, ?, ?)
    ''',
    variables: <Variable<Object>>[
      Variable<String>(id),
      const Variable<String>('2026-02-01T00:00:00.000Z'),
      const Variable<String>('2026-02-01T00:00:00.000Z'),
      const Variable<String>('w12-legacy-store'),
      Variable<String>('Legacy $id'),
      Variable<double>(stock),
    ],
  );
}

Future<int> _rowCount(
  VentioDriftDatabase db,
  String table,
) async {
  final row = await db.customSelect('SELECT COUNT(*) AS n FROM $table').getSingle();
  return (row.data['n'] as num).toInt();
}

void main() {
  test('AUD-T01C-W12-019 legacy inventory backfill is idempotent across restart and concurrent retry',
      () async {
    // AUD-T01C-W12-AUX-072-RETRY_IDEMPOTENCY
    // AUD-T01C-W12-AUX-072-CONCURRENCY
    // AUD-T01C-W12-AUX-072-RESTART
    final directory = await Directory.systemTemp.createTemp('w12-backfill-');
    final file = File('${directory.path}/legacy.sqlite');
    final db = await _openLegacyDatabase(file: file);
    await _insertLegacyProduct(db, id: 'p-legacy', stock: 9);

    await Future.wait<void>(<Future<void>>[
      InventoryReconciliationRepository.backfillFromLegacyData(db),
      InventoryReconciliationRepository.backfillFromLegacyData(db),
    ]);
    final first = await WarehouseInventoryRepository.getByIdentity(
      db,
      storeId: 'w12-legacy-store',
      warehouseId: 'main',
      productId: 'p-legacy',
    );
    expect(first?.quantity, 9);
    expect(await _rowCount(db, 'inventory_migration_adjustments'), 1);
    expect(await _rowCount(db, 'inventory_reconciliations'), 1);
    await db.close();

    final reopened = VentioDriftDatabase(NativeDatabase(file));
    await reopened.initializeFoundation();
    await InventoryReconciliationRepository.backfillFromLegacyData(reopened);
    final afterRestart = await WarehouseInventoryRepository.getByIdentity(
      reopened,
      storeId: 'w12-legacy-store',
      warehouseId: 'main',
      productId: 'p-legacy',
    );
    expect(afterRestart?.quantity, 9);
    expect(await _rowCount(reopened, 'inventory_migration_adjustments'), 1);
    expect(await _rowCount(reopened, 'inventory_reconciliations'), 1);
    await reopened.close();
    await directory.delete(recursive: true);
  });

  test('AUD-T01C-W12-020 failed legacy backfill rolls back and can be retried',
      () async {
    // AUD-T01C-W12-AUX-072-FAILURE_ATOMICITY
    // AUD-T01C-W12-AUX-072-RETRY_IDEMPOTENCY
    final db = await _openLegacyDatabase();
    addTearDown(db.close);
    await _insertLegacyProduct(db, id: 'p-failing', stock: 4);
    await db.customStatement('''
      CREATE TRIGGER reject_w12_adjustment
      BEFORE INSERT ON inventory_migration_adjustments
      BEGIN SELECT RAISE(ABORT, 'injected W12 migration failure'); END
    ''');

    await expectLater(
      InventoryReconciliationRepository.backfillFromLegacyData(
        db,
        forceMarkerKey: 'w12_failure_test',
      ),
      throwsA(anything),
    );
    expect(await WarehouseInventoryRepository.listBalances(db), isEmpty);
    expect(await _rowCount(db, 'inventory_migration_adjustments'), 0);
    final marker = await db.customSelect(
      "SELECT value FROM migration_meta WHERE key = 'w12_failure_test'",
    ).getSingleOrNull();
    expect(marker, isNull);

    await db.customStatement('DROP TRIGGER reject_w12_adjustment');
    await InventoryReconciliationRepository.backfillFromLegacyData(
      db,
      forceMarkerKey: 'w12_failure_test',
    );
    final restored = await WarehouseInventoryRepository.getByIdentity(
      db,
      storeId: 'w12-legacy-store',
      warehouseId: 'main',
      productId: 'p-failing',
    );
    expect(restored?.quantity, 4);
    expect(await _rowCount(db, 'inventory_migration_adjustments'), 1);
  });

  test('AUD-T01C-W12-021 missing legacy stock column records a completed no-op marker',
      () async {
    // AUD-T01C-W12-AUX-072-INVALID_BOUNDARY
    final db = VentioDriftDatabase(NativeDatabase.memory());
    await db.initializeFoundation();
    addTearDown(db.close);

    await InventoryReconciliationRepository.backfillFromLegacyData(
      db,
      forceMarkerKey: 'w12_missing_legacy_column',
    );
    final marker = await db.customSelect(
      "SELECT value FROM migration_meta WHERE key = 'w12_missing_legacy_column'",
    ).getSingle();
    expect(marker.data['value'], 'done');
    expect(await _rowCount(db, 'inventory_migration_adjustments'), 0);
    expect(await _rowCount(db, 'inventory_reconciliations'), 0);
    expect(await WarehouseInventoryRepository.listBalances(db), isEmpty);
  });
  test('AUX-072 verified pre-retirement file can restore exact legacy stock in isolated database', () async {
    final directory = await Directory.systemTemp.createTemp('r16-legacy-recovery-');
    final file = File('${directory.path}/legacy.sqlite');
    final db = await _openLegacyDatabase(file: file);
    await _insertLegacyProduct(db, id: 'r16-legacy', stock: 9);
    final backupBefore = await db.customSelect("SELECT * FROM products WHERE id = 'r16-legacy'").getSingle();
    final warehouseBefore = (await db.customSelect('SELECT * FROM warehouse_inventory').get()).map((row) => row.data).toList();
    final movementsBefore = (await db.customSelect('SELECT * FROM stock_movements').get()).map((row) => row.data).toList();
    final backup = await InventoryReconciliationRepository.retireLegacyStockWithRecovery(db);
    expect(backup, isNotNull);
    final backupPath = backup!;
    expect(await File(backupPath).exists(), isTrue);
    expect((await db.customSelect('PRAGMA table_info(products)').get()).any((row) => row.data['name'] == 'stock'), isFalse);
    expect((await WarehouseInventoryRepository.getByIdentity(db,
      storeId: 'w12-legacy-store', warehouseId: 'main', productId: 'r16-legacy'))?.quantity, 9);
    expect(await InventoryReconciliationRepository.retireLegacyStockWithRecovery(db), isNull);
    final preserved = await db.customSelect(
      "SELECT value FROM migration_meta WHERE key = '${InventoryReconciliationRepository.legacyStockRecoveryKey}'").getSingle();
    expect(preserved.data['value'], backup);
    await db.close();
    // Recovery uses a separate file, not a destructive replacement of production.
    final restoredFile = await File(backupPath).copy('${directory.path}/restored.sqlite');
    final restored = VentioDriftDatabase(NativeDatabase(restoredFile));
    try {
      final integrity = await restored.customSelect('PRAGMA quick_check').getSingle();
      expect(integrity.data.values.single, 'ok');
      expect((await restored.customSelect("SELECT * FROM products WHERE id = 'r16-legacy'").getSingle()).data, backupBefore.data);
      expect((await restored.customSelect('SELECT * FROM warehouse_inventory').get()).map((row) => row.data).toList(), warehouseBefore);
      expect((await restored.customSelect('SELECT * FROM stock_movements').get()).map((row) => row.data).toList(), movementsBefore);
      expect(await _rowCount(restored, 'inventory_migration_adjustments'), 0);
    } finally {
      await restored.close();
      await directory.delete(recursive: true);
    }
  });

}
