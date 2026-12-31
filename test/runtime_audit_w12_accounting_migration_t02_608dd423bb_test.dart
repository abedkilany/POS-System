// T02 targeted integration: bb9aa89b4ef426967c623412df370776180302ae
// Original witness: test/runtime_audit_w12_accounting_migration_test.dart
// Only the ledger-routed test registrations are retained; runtime NOT_RUN.
import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/models/journal_entry.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Future<int> _count(String table) async {
  final row = await SqliteMigrationManager.database!
      .customSelect('SELECT COUNT(*) AS n FROM $table')
      .getSingle();
  return (row.data['n'] as num).toInt();
}

Future<void> _clearMigrationMarker() async {
  await SqliteMigrationManager.database!.customStatement(
    "DELETE FROM accounting_settings WHERE key = 'inventory_account_reclass_v13'",
  );
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);


  // AUD-T01C-W12-AUX-064-INVALID_BOUNDARY
  test('AUD-T01C-W12-AUX064-I-01 classification blocks a ledger valuation mismatch',
      () async {
    final store = await support.readyPhase5SqliteStore();
    await _clearMigrationMarker();
    final product = support.phase5Product(
      id: 'w12-reclass-mismatch-product',
      code: 'W12-RM',
      stock: 0,
      cost: 2,
    );
    await store.catalog.addOrUpdateProduct(product);
    final warehouse = await store.inventory.createWarehouse(
      name: 'W12 reclass mismatch',
      code: 'W12-RM',
    );
    await store.inventory.adjustStock(
      productId: product.id,
      warehouseId: warehouse.id,
      quantityDelta: 5,
      reason: 'mismatch fixture opening inventory',
    );
    final db = SqliteMigrationManager.database!;
    final batch = await db.customSelect(
      "SELECT id FROM inventory_batches WHERE product_id = ? AND deleted_at = '' LIMIT 1",
      variables: <Variable<Object>>[Variable<String>(product.id)],
    ).getSingle();
    await db.customStatement(
      'UPDATE inventory_batches SET unit_cost = 1 WHERE id = ?',
      <Object?>[batch.read<String>('id')],
    );
    final journalCountBeforeMigration = await _count('journal_entries');

    expect(await AccountingService.ensureInventoryAccountClassificationMigration(), isFalse);
    final marker = await db.customSelect(
      "SELECT value FROM accounting_settings WHERE key = 'inventory_account_reclass_v13'",
    ).getSingle();
    expect(marker.data['value'].toString(), startsWith('blocked:'));
    expect(await _count('journal_entries'), journalCountBeforeMigration);
  });



}
