import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/settings/settings_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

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
  tearDown(() async {
    AccountingService.setMutationListener(null);
    await support.shutdownPhase5SqliteStoreForTesting();
  });

  testWidgets(
    'AUD-T01C-M02-W1-SET-016-X-01 Settings device drawer link is visible to cash drawer lookup',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = (await tester.runAsync(support.readyPhase5SqliteStore))!;
      final database = SqliteMigrationManager.database!;
      final deviceId = store.sync.deviceId.trim();
      expect(deviceId, isNotEmpty);
      await tester.runAsync(() async {
        await AccountingService.createCashLocation(
          name: 'M02 W1 linkable terminal drawer',
          type: 'cash_drawer',
          code: 'M02-W1-LINKABLE-DRAWER',
        );
      });
      final drawerRow = await database.customSelect(
        "SELECT id FROM cash_locations WHERE code = 'M02-W1-LINKABLE-DRAWER' AND deleted_at = ''",
      ).getSingle();
      final drawerId = drawerRow.read<String>('id');
      await tester.runAsync(() async {
        await store.security.applySessionUser(
          activeUser: const AppUser(
            id: 'm02-w1-set016-manager',
            fullName: 'Cash drawer manager',
            username: 'm02-w1-set016-manager',
            passwordHash: '',
            roleId: 'm02-w1-set016-manager-role',
          ),
          currentRole: 'Cash drawer manager',
          permissions: const <String>{
            AppPermission.settingsView,
            AppPermission.cashBoxManage,
          },
          rememberLogin: false,
        );
      });

      await tester.pumpWidget(_settings(store));
      await tester.runAsync(() async {
        await AccountingService.listActiveCashLocations(includeBank: false);
      });
      await tester.pumpAndSettle();
      await tester.tap(find.text('Devices'));
      await tester.runAsync(() async {
        await AccountingService.listActiveCashLocations(includeBank: false);
      });
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(tester.element(find.byType(SettingsPage)));
      final drawerDropdown = find.byWidgetPredicate(
        (widget) => widget is DropdownButtonFormField<String> &&
            widget.decoration?.labelText == tr.text('linked_cash_drawer'),
      );
      expect(drawerDropdown, findsOneWidget);
      await tester.tap(drawerDropdown);
      await tester.pumpAndSettle();
      await tester.tap(find.text('M02 W1 linkable terminal drawer').last);
      await tester.pumpAndSettle();
      final save = find.widgetWithText(FilledButton, tr.text('save'));
      await tester.ensureVisible(save);
      await tester.runAsync(() async {
        await tester.tap(save);
      });
      await tester.pumpAndSettle();

      final linked = await database.customSelect(
        'SELECT device_id FROM cash_locations WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(drawerId)],
      ).getSingle();
      expect(linked.read<String>('device_id'), deviceId);
      final accountingConsumer = await AccountingService.currentCashDrawerForDevice(
        deviceId: deviceId,
      );
      expect(accountingConsumer?.id, drawerId);
      expect(accountingConsumer?.referenceId, deviceId);
    },
  );
}
