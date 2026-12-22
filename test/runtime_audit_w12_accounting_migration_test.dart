import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';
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
}
