import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/app_user.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M02-W3-INV-002-FA-01 failed sale warehouse setting write preserves preimage',
    () async {
      final store = await support.readyPhase5SqliteStore();
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'w3-inv002-settings-manager',
          fullName: 'W3 INV002 Settings Manager',
          username: 'w3-inv002-settings-manager',
          passwordHash: '',
          roleId: 'w3-inv002-settings-manager-role',
          extraPermissions: <String>{AppPermission.settingsManage},
        ),
        currentRole: 'w3-inv002-settings-manager-role',
        permissions: const <String>{AppPermission.settingsManage},
        rememberLogin: false,
      );
      const before = 'w3-inv002-sale-warehouse-before';
      const requested = 'w3-inv002-sale-warehouse-after';
      await store.inventory.setSaleWarehouseId(before);
      final settingKey =
          'sale_warehouse_v1_${store.runtime.identity.storeId}_'
          '${store.runtime.identity.branchId.trim()}';
      final db = SqliteMigrationManager.database!;

      await db.customStatement('''
        CREATE TEMP TRIGGER w3_abort_sale_warehouse_setting
        BEFORE INSERT ON settings
        WHEN NEW.key = '$settingKey'
        BEGIN
          SELECT RAISE(ABORT, 'injected W3 sale warehouse setting failure');
        END
      ''');
      try {
        await expectLater(
          store.inventory.setSaleWarehouseId(requested),
          throwsA(
            predicate<Object>(
              (error) => error
                  .toString()
                  .contains('injected W3 sale warehouse setting failure'),
            ),
          ),
        );
      } finally {
        await db.customStatement(
          'DROP TRIGGER IF EXISTS w3_abort_sale_warehouse_setting',
        );
      }

      expect(store.inventory.saleWarehouseId, before);
      final setting = await db.customSelect(
        'SELECT value FROM settings WHERE key = ?',
        variables: <Variable<Object>>[Variable<String>(settingKey)],
      ).getSingle();
      expect(setting.read<String>('value'), before);
      final mirror = await db.customSelect(
        'SELECT value FROM local_key_values WHERE key = ?',
        variables: <Variable<Object>>[Variable<String>(settingKey)],
      ).getSingle();
      expect(mirror.read<String>('value'), before);
    },
  );
}
