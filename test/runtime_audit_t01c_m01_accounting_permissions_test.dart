import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/accounting/accounting_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Future<void> _setActor(AppStore store, bool canManage) async {
  final grants = {
    AppPermission.accountingView,
    if (canManage) AppPermission.accountingManage,
  };
  final id = canManage ? 'm01-accounting-operator' : 'm01-accounting-viewer';
  await store.security.applySessionUser(
    activeUser: AppUser(
      id: id,
      fullName: id,
      username: id,
      roleId: 'm01-accounting-fixture-role',
      passwordHash: '',
      extraPermissions: grants,
    ),
    currentRole: 'M01 accounting fixture',
    permissions: grants,
    rememberLogin: false,
  );
  expect(store.security.canViewAccounting, isTrue);
  expect(store.security.canManageAccounting, canManage);
}

Future<AppLocalizations> _mount(WidgetTester tester, AppStore store) async {
  await tester.pumpWidget(MaterialApp(
    locale: const Locale('en'),
    localizationsDelegates: const [
      AppLocalizations.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    supportedLocales: const [Locale('en'), Locale('ar')],
    home: Scaffold(
      body: AccountingPage(
        key: ValueKey(store.security.activeUser?.id),
        store: store,
      ),
    ),
  ));
  await tester.pumpAndSettle();
  return AppLocalizations.of(tester.element(find.byType(AccountingPage)));
}

Future<void> _tab(WidgetTester tester, String label) async {
  final tab = find.widgetWithText(Tab, label);
  expect(tab, findsOneWidget);
  await tester.ensureVisible(tab);
  await tester.tap(tab);
  await tester.pumpAndSettle();
}

Finder _filledButton(String label) => find.ancestor(
      of: find.text(label),
      matching: find.byWidgetPredicate((widget) => widget is FilledButton),
    );

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'accounting viewer can read the chart without its create edit toggle or delete routes',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final store = (await tester.runAsync(() async {
        final ready = await support.readyPhase5SqliteStore();
        await AccountingService.createAccount(
          code: '000-M01',
          name: 'M01 chart actor fixture',
          type: 'expense',
          normalBalance: 'debit',
        );
        await _setActor(ready, true);
        return ready;
      }))!;
      final tr = await _mount(tester, store);
      await _tab(tester, 'Accounting operations');
      await _tab(tester, tr.text('chart_of_accounts'));

      final create = _filledButton(tr.text('new_account'));
      final row = find.widgetWithText(ListTile, '000-M01 • M01 chart actor fixture');
      final menu = find.descendant(
        of: row,
        matching: find.byType(PopupMenuButton<String>),
      );
      expect(create, findsOneWidget);
      expect(tester.widget<FilledButton>(create).onPressed, isNotNull);
      expect(row, findsOneWidget);
      expect(menu, findsOneWidget);
      await tester.tap(menu);
      await tester.pumpAndSettle();
      for (final action in ['edit', 'deactivate', 'delete']) {
        expect(find.widgetWithText(PopupMenuItem<String>, tr.text(action)),
            findsOneWidget);
      }
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      await tester.runAsync(() => _setActor(store, false));
      await _mount(tester, store);
      await _tab(tester, 'Accounting operations');
      await _tab(tester, tr.text('chart_of_accounts'));
      expect(row, findsOneWidget);
      expect(create, findsOneWidget);
      expect(tester.widget<FilledButton>(create).onPressed, isNull);
      expect(menu, findsNothing);
      await tester.tap(create);
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);

      final persisted = (await tester.runAsync(() async {
        final result = await SqliteMigrationManager.database!.customSelect(
          "SELECT name, is_active, deleted_at FROM accounts WHERE code = '000-M01'",
        ).getSingle();
        return result.data;
      }))!;
      expect(persisted['name'], 'M01 chart actor fixture');
      expect(persisted['is_active'], 1);
      expect(persisted['deleted_at'], isEmpty);
    },
  );

  testWidgets(
    'read-only accounting keeps exact administrative creation and posting controls disabled',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final store = (await tester.runAsync(() async {
        final ready = await support.readyPhase5SqliteStore();
        await _setActor(ready, true);
        return ready;
      }))!;
      final tr = await _mount(tester, store);
      await _tab(tester, 'Administration');
      expect(find.widgetWithText(Tab, 'Accounting administration'), findsOneWidget);

      const controls = [
        'manual_journal',
        'create_vault',
        'create_cash_drawer',
        'opening_balances',
        'payment_account',
        'cheque',
        'create_period',
        'fixed_asset',
        'run_depreciation',
        'cost_center',
        'branch',
      ];
      Finder button(String key) =>
          _filledButton(tr.text(key));
      for (final key in controls) {
        expect(button(key), findsOneWidget);
        expect(tester.widget<FilledButton>(button(key)).onPressed, isNotNull);
      }

      Future<Map<String, Object?>> state() async {
        final row = await SqliteMigrationManager.database!.customSelect('''
          SELECT
            (SELECT COUNT(*) FROM journal_entries) AS journals,
            (SELECT COUNT(*) FROM cash_locations) AS locations,
            (SELECT COUNT(*) FROM payment_accounts) AS payment_accounts,
            (SELECT COUNT(*) FROM cheques) AS cheques,
            (SELECT COUNT(*) FROM accounting_periods) AS periods,
            (SELECT COUNT(*) FROM fixed_assets) AS assets,
            (SELECT COUNT(*) FROM fixed_asset_depreciation) AS depreciation,
            (SELECT COUNT(*) FROM cost_centers) AS cost_centers,
            (SELECT COUNT(*) FROM accounting_branches) AS branches
        ''').getSingle();
        return row.data;
      }

      final baseline = await tester.runAsync(state);
      expect(baseline, isNotNull);
      await tester.runAsync(() => _setActor(store, false));
      await _mount(tester, store);
      await _tab(tester, 'Administration');
      expect(find.text(tr.text('accounting_read_only_permission')), findsOneWidget);
      for (final key in controls) {
        final action = button(key);
        expect(action, findsOneWidget);
        expect(tester.widget<FilledButton>(action).onPressed, isNull, reason: key);
        await tester.ensureVisible(action);
        await tester.tap(action);
        await tester.pumpAndSettle();
        expect(find.byType(AlertDialog), findsNothing, reason: key);
      }
      expect(await tester.runAsync(state), baseline);
    },
  );
}
