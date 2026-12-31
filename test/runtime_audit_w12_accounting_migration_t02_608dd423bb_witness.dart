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

  test('AUD-T01C-W12-022 zero-value inventory reclassification completes once across retry and restart',
      () async {
    // AUD-T01C-W12-AUX-064-NORMAL
    // AUD-T01C-W12-AUX-064-RETRY_IDEMPOTENCY
    // AUD-T01C-W12-AUX-064-CONCURRENCY
    // AUD-T01C-W12-AUX-064-RESTART
    final store = await support.readyPhase5SqliteStore();
    await _clearMigrationMarker();
    final journalCount = await _count('journal_entries');

    final results = await Future.wait<bool>(<Future<bool>>[
      AccountingService.ensureInventoryAccountClassificationMigration(),
      AccountingService.ensureInventoryAccountClassificationMigration(),
    ]);
    expect(results, everyElement(isTrue));
    final marker = await SqliteMigrationManager.database!.customSelect(
      "SELECT value FROM accounting_settings WHERE key = 'inventory_account_reclass_v13'",
    ).getSingle();
    expect(marker.data['value'], 'completed');
    expect(await _count('journal_entries'), journalCount);

    await store.runtime.prepareForShutdown();
    store.dispose();
    final restarted = AppStore();
    await restarted.runtime.initialize();
    await restarted.runtime.ensureHeavyDataLoaded(failOnError: true);
    expect(await AccountingService.ensureInventoryAccountClassificationMigration(), isTrue);
    final persisted = await SqliteMigrationManager.database!.customSelect(
      "SELECT value FROM accounting_settings WHERE key = 'inventory_account_reclass_v13'",
    ).getSingle();
    expect(persisted.data['value'], 'completed');
    expect(await _count('journal_entries'), journalCount);
    await restarted.runtime.prepareForShutdown();
    restarted.dispose();
  });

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

  test('AUD-T01C-W12-023 marker write failure is atomic and the migration can retry',
      () async {
    // AUD-T01C-W12-AUX-064-FAILURE_ATOMICITY
    // AUD-T01C-W12-AUX-064-RETRY_IDEMPOTENCY
    await support.readyPhase5SqliteStore();
    await _clearMigrationMarker();
    await SqliteMigrationManager.database!.customStatement('''
      CREATE TRIGGER reject_w12_inventory_reclass_marker
      BEFORE INSERT ON accounting_settings
      WHEN NEW.key = 'inventory_account_reclass_v13'
      BEGIN SELECT RAISE(ABORT, 'injected W12 reclassification failure'); END
    ''');
    await expectLater(
      AccountingService.ensureInventoryAccountClassificationMigration(),
      throwsA(anything),
    );
    final absent = await SqliteMigrationManager.database!.customSelect(
      "SELECT value FROM accounting_settings WHERE key = 'inventory_account_reclass_v13'",
    ).getSingleOrNull();
    expect(absent, isNull);

    await SqliteMigrationManager.database!.customStatement(
      'DROP TRIGGER reject_w12_inventory_reclass_marker',
    );
    expect(await AccountingService.ensureInventoryAccountClassificationMigration(), isTrue);
    final completed = await SqliteMigrationManager.database!.customSelect(
      "SELECT value FROM accounting_settings WHERE key = 'inventory_account_reclass_v13'",
    ).getSingle();
    expect(completed.data['value'], 'completed');
  });

  test('AUD-T01C-W12-027 reclassification journal can be reversed without changing physical inventory',
      () async {
    // AUD-T01C-W12-AUX-064-REVERSAL
    final store = await support.readyPhase5SqliteStore();
    final product = support.phase5Product(
      id: 'w12-reclass-product',
      code: 'W12-RECLASS',
      stock: 0,
      cost: 2,
    );
    await store.catalog.addOrUpdateProduct(product);
    final warehouse = await store.inventory.createWarehouse(
      name: 'W12 reclass warehouse',
      code: 'W12-RW',
    );
    await store.inventory.adjustStock(
      productId: product.id,
      warehouseId: warehouse.id,
      quantityDelta: 5,
      reason: 'physical fixture for inventory reclassification',
    );
    final db = SqliteMigrationManager.database!;
    final originalAdjustments = await db.customSelect(
      "SELECT id FROM journal_entries WHERE reference_type = 'inventory_adjustment' AND reference_no = ? AND deleted_at = ''",
      variables: <Variable<Object>>[const Variable<String>('W12-RECLASS')],
    ).get();
    for (final row in originalAdjustments) {
      final id = row.data['id']?.toString() ?? '';
      await db.customStatement(
        'DELETE FROM journal_lines WHERE entry_id = ?',
        variables: <Variable<Object>>[Variable<String>(id)],
      );
      await db.customStatement(
        'DELETE FROM journal_entries WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(id)],
      );
    }
    final inventoryAsset = await AccountingService.resolveAccountRoleForDatabase(
      db,
      'inventory_asset',
    );
    final countGain = await AccountingService.resolveAccountRoleForDatabase(
      db,
      'inventory_count_gain',
    );
    await AccountingService.createPostedEntry(
      JournalEntryDraft(
        entryDate: DateTime.utc(2026, 2, 2),
        referenceType: 'w12_fixture',
        referenceId: 'w12-general-inventory-opening',
        description: 'Opening general inventory balance for reclassification test',
        source: 'system',
        storeId: store.runtime.identity.storeId,
        branchId: store.runtime.identity.branchId,
        lines: <JournalLineDraft>[
          JournalLineDraft(accountId: inventoryAsset, debit: 10, credit: 0),
          JournalLineDraft(accountId: countGain, debit: 0, credit: 10),
        ],
      ),
      database: db,
    );
    await _clearMigrationMarker();
    expect(await AccountingService.ensureInventoryAccountClassificationMigration(), isTrue);
    final migration = await db.customSelect(
      "SELECT id FROM journal_entries WHERE reference_type = 'inventory_account_reclass' AND reference_id = 'inventory_account_reclass_v13' AND deleted_at = ''",
    ).getSingle();
    final migrationEntryId = migration.data['id'] as String;
    final originalLines = await db.customSelect(
      'SELECT account_id AS accountId, debit, credit FROM journal_lines WHERE entry_id = ? ORDER BY account_id',
      variables: <Variable<Object>>[Variable<String>(migrationEntryId)],
    ).get();
    expect(originalLines, isNotEmpty);
    await AccountingService.reverseEntryForReference(
      referenceType: 'inventory_account_reclass',
      referenceId: 'inventory_account_reclass_v13',
      reason: 'reverse test reclassification',
      createdBy: 'W12 test',
    );
    final reversal = await db.customSelect(
      'SELECT id FROM journal_entries WHERE reversed_entry_id = ? AND deleted_at = \'\' AND status = \'posted\'',
      variables: <Variable<Object>>[Variable<String>(migrationEntryId)],
    ).getSingle();
    expect(reversal.data['id'], isNotEmpty);
    final sourceEntry = await db.customSelect(
      'SELECT id, deleted_at FROM journal_entries WHERE id = ?',
      variables: <Variable<Object>>[Variable<String>(migrationEntryId)],
    ).getSingle();
    expect(sourceEntry.data['id'], migrationEntryId);
    expect(sourceEntry.data['deleted_at'], '');
    final reversalLines = await db.customSelect(
      'SELECT account_id AS accountId, debit, credit FROM journal_lines WHERE entry_id = ? ORDER BY account_id',
      variables: <Variable<Object>>[Variable<String>(reversal.data['id'] as String)],
    ).get();
    expect(reversalLines, hasLength(originalLines.length));
    for (var index = 0; index < originalLines.length; index += 1) {
      final original = originalLines[index].data;
      final compensating = reversalLines[index].data;
      expect(compensating['accountId'], original['accountId']);
      expect(compensating['debit'], original['credit']);
      expect(compensating['credit'], original['debit']);
    }
    final sourceQuantity = await support.sqliteWarehouseQuantity(
      productId: product.id,
      warehouseId: warehouse.id,
      storeId: store.runtime.identity.storeId,
    );
    expect(sourceQuantity, 5);
  });

}
