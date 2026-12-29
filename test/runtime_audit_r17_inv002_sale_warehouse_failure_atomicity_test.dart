import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/warehouse.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-R17-INV002-FA-01 failed sale warehouse setting write preserves durable and visible preimage',
    () async {
      final store = await support.readyPhase5SqliteStore();
      final settingKey =
          'sale_warehouse_v1_${store.appIdentity.storeId.trim()}_${store.appIdentity.branchId.trim()}';
      final before = Warehouse.defaultId;
      const after = 'r17-inv002-failure-warehouse';
      await store.inventory.setSaleWarehouseId(before);

      final db = SqliteMigrationManager.database!;
      await db.customStatement('''
        CREATE TEMP TRIGGER r17_fail_sale_warehouse_setting
        BEFORE INSERT ON settings
        WHEN NEW.key = '$settingKey'
        BEGIN
          SELECT RAISE(ABORT, 'injected sale warehouse setting failure');
        END
      ''');

      await expectLater(
        store.inventory.setSaleWarehouseId(after),
        throwsA(
          predicate<Object>(
            (error) =>
                error.toString().contains('injected sale warehouse setting failure'),
          ),
        ),
      );

      expect(store.inventory.saleWarehouseId, before);
      final setting = await db.customSelect(
        'SELECT value FROM settings WHERE key = ?',
        variables: <Variable<Object>>[Variable<String>(settingKey)],
      ).getSingle();
      expect(setting.read<String>('value'), before);
      final compatibilityMirror = await db.customSelect(
        'SELECT value FROM local_key_values WHERE key = ?',
        variables: <Variable<Object>>[Variable<String>(settingKey)],
      ).getSingle();
      expect(compatibilityMirror.read<String>('value'), before);
    },
  );
}
