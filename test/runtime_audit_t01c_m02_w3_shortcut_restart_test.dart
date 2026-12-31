import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/shortcuts/app_shortcuts.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test('M02-W3 edited sale shortcut survives a fresh local store', () async {
    await support.readyPhase5SqliteStore();
    final edited = SaleShortcutSettings.defaults().copyWithSaleActionKey(
      SaleShortcutAction.searchProduct,
      'F6',
    );
    await edited.save();
    expect(
      SaleShortcutSettings.load().keyForSaleAction(SaleShortcutAction.searchProduct),
      'F6',
    );

    await support.shutdownPhase5SqliteStoreForTesting();
    final status = await SqliteMigrationManager.initializeFromExistingSqliteIfValidated();
    expect(status.sqliteFoundationReady, isTrue);
    await LocalDatabaseService.useSqliteDatabaseForTesting(SqliteMigrationManager.database!);
    await LocalDatabaseService.initialize();
    final restarted = AppStore();
    addTearDown(() async {
      await restarted.runtime.prepareForShutdown();
      restarted.dispose();
    });
    await restarted.runtime.initialize(hydrateHeavyData: false);

    expect(
      SaleShortcutSettings.load().keyForSaleAction(SaleShortcutAction.searchProduct),
      'F6',
    );
  });
}
