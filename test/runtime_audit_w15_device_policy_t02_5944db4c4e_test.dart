// T02 targeted integration: 3d41b7fda415587e5d9069bb5d5697b65ebbc106
// Original witness: test/runtime_audit_w15_device_policy_test.dart
// Only the ledger-routed test registrations are retained; runtime NOT_RUN.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:drift/drift.dart' hide isNotNull;
import 'package:ventio/core/shortcuts/app_shortcuts.dart';
import 'package:ventio/core/services/barcode_feedback_service.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/services/print_service.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/print_settings.dart';
import 'package:ventio/features/settings/settings_page.dart';
import 'package:ventio/features/sales/sales_page.dart';
import 'package:ventio/models/sale_item.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Future<double> _openDeficit(String productId) async {
  final row = await SqliteMigrationManager.database!.customSelect(
    "SELECT COALESCE(SUM(quantity_open), 0) AS n FROM inventory_stock_deficits WHERE product_id = ? AND status = 'open'",
    variables: <Variable<Object>>[Variable<String>(productId)],
  ).getSingle();
  return (row.data['n'] as num).toDouble();
}

Future<void> _useSettingsReader(AppStore store, {bool canView = true}) async {
  final grants = canView ? <String>{AppPermission.settingsView} : <String>{};
  await store.security.applySessionUser(
    activeUser: store.security.activeUser!.copyWith(
      roleId: 'w15-settings-reader',
      extraPermissions: grants,
    ),
    currentRole: 'Settings reader',
    permissions: grants,
    rememberLogin: false,
  );
  expect(store.security.hasPermission(AppPermission.settingsView), canView);
  expect(store.security.hasPermission(AppPermission.settingsManage), isFalse);
}

void main() {
  late AppStore store;

  setUp(() async {
    store = await support.readyPhase5SqliteStore();
  });

  tearDown(() async {
    AccountingService.setMutationListener(null);
    await support.shutdownPhase5SqliteStoreForTesting();
  });





















  testWidgets(
    'AUD-T01C-M02-W2-SET-008-I-01 blank invoice prefix saves the documented default',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(MaterialApp(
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
            store: store,
            themeMode: ThemeMode.light,
            onLocaleChanged: (_) {},
            onThemeModeChanged: (_) {},
          ),
        ),
      ));
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(tester.element(find.byType(SettingsPage)));
      await tester.tap(find.text(tr.text('settings_documents')));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, tr.text('edit')));
      await tester.pumpAndSettle();

      final invoicePrefixField = find.byWidgetPredicate(
        (widget) => widget is TextField &&
            widget.decoration?.labelText == tr.text('invoice_prefix'),
      );
      expect(invoicePrefixField, findsOneWidget);
      await tester.enterText(invoicePrefixField, '   ');
      await tester.tap(find.widgetWithText(FilledButton, tr.text('save')));
      await tester.pumpAndSettle();

      expect(store.runtime.profile.documentNumbering.invoicePrefix, 'INV-');
      final storedProfile = await SqliteMigrationManager.database!.customSelect(
        "SELECT value FROM settings WHERE key = 'store_profile_v5'",
      ).getSingle();
      final json = jsonDecode(storedProfile.read<String>('value'))
          as Map<String, dynamic>;
      expect(
        (json['documentNumbering'] as Map<String, dynamic>)['invoicePrefix'],
        'INV-',
      );
    },
  );

  testWidgets(
    'AUD-T01C-M02-W2-SET-002-X-01 settings UI changes accounting cash policy',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await store.sync.ensureLoaded();
      await AccountingService.createCashLocation(
        name: 'Settings policy drawer',
        type: 'cash_drawer',
        code: 'W2-SET-002-CASH',
        storeId: store.runtime.identity.storeId,
        branchId: store.runtime.identity.branchId,
      );
      final drawerId = (await SqliteMigrationManager.database!.customSelect(
        "SELECT id FROM cash_locations WHERE code = 'W2-SET-002-CASH'",
      ).getSingle()).read<String>('id');
      await AccountingService.recordOpeningCashLocationBalance(
        cashLocationId: drawerId,
        amount: 10,
        storeId: store.runtime.identity.storeId,
        branchId: store.runtime.identity.branchId,
      );
      expect(store.runtime.profile.allowNegativeCashBalance, isFalse);
      await expectLater(
        AccountingService.ensureCashOutflowAllowed(
          cashLocationId: drawerId,
          amount: 25,
        ),
        throwsStateError,
      );

      await tester.pumpWidget(MaterialApp(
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
            store: store,
            themeMode: ThemeMode.light,
            onLocaleChanged: (_) {},
            onThemeModeChanged: (_) {},
          ),
        ),
      ));
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(tester.element(find.byType(SettingsPage)));
      final negativeCashSwitch = find.widgetWithText(
        SwitchListTile,
        tr.text('allow_negative_cash_balance'),
      );
      await tester.scrollUntilVisible(
        negativeCashSwitch,
        250,
        scrollable: find.byType(Scrollable).first,
      );
      expect(negativeCashSwitch, findsOneWidget);
      await tester.tap(negativeCashSwitch);
      await tester.pumpAndSettle();

      expect(store.runtime.profile.allowNegativeCashBalance, isTrue);
      expect(AccountingService.allowNegativeCashBalance, isTrue);
      await AccountingService.ensureCashOutflowAllowed(
        cashLocationId: drawerId,
        amount: 25,
      );
      final settingChange = store.sync.changes.lastWhere(
        (change) => change.entityType == 'store_profile',
      );
      expect(settingChange.payload['allowNegativeCashBalance'], isTrue);
      final durablePolicyRow = await SqliteMigrationManager.database!
          .customSelect(
        "SELECT value FROM settings WHERE key = 'store_profile_v5'",
      ).getSingle();
      final durablePolicy =
          jsonDecode(durablePolicyRow.read<String>('value'))
              as Map<String, dynamic>;
      expect(durablePolicy['allowNegativeCashBalance'], isTrue);
    },
  );

  testWidgets(
    'AUD-T01C-M02-W2-SET-015-R-01 cash policy survives SQLite and AppStore reopen',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(MaterialApp(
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
            store: store,
            themeMode: ThemeMode.light,
            onLocaleChanged: (_) {},
            onThemeModeChanged: (_) {},
          ),
        ),
      ));
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(tester.element(find.byType(SettingsPage)));
      final negativeCashSwitch = find.widgetWithText(
        SwitchListTile,
        tr.text('allow_negative_cash_balance'),
      );
      await tester.scrollUntilVisible(
        negativeCashSwitch,
        250,
        scrollable: find.byType(Scrollable).first,
      );
      expect(store.runtime.profile.allowNegativeCashBalance, isFalse);
      await tester.tap(negativeCashSwitch);
      await tester.pumpAndSettle();
      expect(store.runtime.profile.allowNegativeCashBalance, isTrue);
      expect(AccountingService.allowNegativeCashBalance, isTrue);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await store.runtime.prepareForShutdown();
      store.dispose();
      await SqliteMigrationManager.shutdown();
      final reopenStatus =
          await SqliteMigrationManager.initializeFromExistingSqliteIfValidated();
      expect(reopenStatus.sqliteFoundationReady, isTrue);
      await LocalDatabaseService.useSqliteDatabaseForTesting(
        SqliteMigrationManager.database!,
      );
      await LocalDatabaseService.initialize();

      final restarted = AppStore();
      await restarted.runtime.initialize();
      expect(restarted.runtime.profile.allowNegativeCashBalance, isTrue);
      expect(AccountingService.allowNegativeCashBalance, isTrue);
      final durableRow = await SqliteMigrationManager.database!.customSelect(
        "SELECT value FROM settings WHERE key = 'store_profile_v5'",
      ).getSingle();
      final durableProfile =
          jsonDecode(durableRow.read<String>('value')) as Map<String, dynamic>;
      expect(durableProfile['allowNegativeCashBalance'], isTrue);
      await restarted.runtime.prepareForShutdown();
      restarted.dispose();
    },
  );
}
