import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/settings/settings_page.dart';
import 'package:ventio/models/app_user.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Widget _settings(AppStore store) => MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
      home: Scaffold(
        body: SettingsPage(
          onLocaleChanged: (_) {},
          onThemeModeChanged: (_) {},
          themeMode: ThemeMode.system,
          store: store,
        ),
      ),
    );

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

  testWidgets(
    'AUD-T01C-M02-W3-INV-002-FA-02 failed SettingsPage dropdown save exposes local split state',
    (tester) async {
      tester.view.physicalSize = const Size(1600, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = (await tester.runAsync(support.readyPhase5SqliteStore))!;
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'w3-inv002-ui-settings-manager',
          fullName: 'W3 INV002 UI Settings Manager',
          username: 'w3-inv002-ui-settings-manager',
          passwordHash: '',
          roleId: 'w3-inv002-ui-settings-manager-role',
          extraPermissions: <String>{AppPermission.settingsManage},
        ),
        currentRole: 'w3-inv002-ui-settings-manager-role',
        permissions: const <String>{AppPermission.settingsManage},
        rememberLogin: false,
      );
      final beforeWarehouse = await store.inventory.createWarehouse(
        name: 'W3 INV002 failure before',
        code: 'W3-I2-BEFORE',
      );
      final afterWarehouse = await store.inventory.createWarehouse(
        name: 'W3 INV002 failure after',
        code: 'W3-I2-AFTER',
      );
      await store.inventory.setSaleWarehouseId(beforeWarehouse.id);
      final settingKey =
          'sale_warehouse_v1_${store.runtime.identity.storeId}_'
          '${store.runtime.identity.branchId.trim()}';
      final db = SqliteMigrationManager.database!;
      await db.customStatement('''
        CREATE TEMP TRIGGER w3_abort_sale_warehouse_ui_setting
        BEFORE INSERT ON settings
        WHEN NEW.key = '$settingKey'
        BEGIN
          SELECT RAISE(ABORT, 'injected W3 sale warehouse UI failure');
        END
      ''');

      await tester.pumpWidget(_settings(store));
      await tester.pumpAndSettle();
      final page = tester.element(find.byType(SettingsPage));
      final labels = AppLocalizations.of(page);
      final saleDropdown = tester
          .widgetList<DropdownButtonFormField<String>>(
            find.byType(DropdownButtonFormField<String>),
          )
          .firstWhere((field) =>
              field.initialValue == beforeWarehouse.id &&
              field.decoration?.labelText == labels.text('warehouse'));
      await tester.ensureVisible(find.byWidget(saleDropdown));
      await tester.tap(find.byWidget(saleDropdown));
      await tester.pumpAndSettle();
      await tester.tap(find.text(afterWarehouse.name).last);
      await tester.pumpAndSettle();

      expect(find.text(afterWarehouse.name), findsOneWidget);
      expect(
        find.textContaining('injected W3 sale warehouse UI failure'),
        findsOneWidget,
      );
      expect(store.inventory.saleWarehouseId, beforeWarehouse.id);
      final setting = await db.customSelect(
        'SELECT value FROM settings WHERE key = ?',
        variables: <Variable<Object>>[Variable<String>(settingKey)],
      ).getSingle();
      expect(setting.read<String>('value'), beforeWarehouse.id);
      final mirror = await db.customSelect(
        'SELECT value FROM local_key_values WHERE key = ?',
        variables: <Variable<Object>>[Variable<String>(settingKey)],
      ).getSingle();
      expect(mirror.read<String>('value'), beforeWarehouse.id);
      await db.customStatement(
        'DROP TRIGGER IF EXISTS w3_abort_sale_warehouse_ui_setting',
      );
    },
  );
}
