import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/features/accounting/accounting_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'AUD-T01C-M01-W2-ACC005-PERM restricted accounting viewer cannot change cash account role',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);

      final store = await support.readyPhase5SqliteStore();
      final requested = await AccountingService.createAccount(
        code: 'M01-W2-ACC005-PERM',
        name: 'M01 W2 permission target account',
        type: 'asset',
        normalBalance: 'debit',
        subtype: 'cash',
      );
      final database = SqliteMigrationManager.database!;
      final before = await database.customSelect(
        "SELECT key, account_id FROM accounting_settings "
        "WHERE key IN ('role_cash_account_id', 'default_cash_account_id') "
        'ORDER BY key',
      ).get();
      expect(before, hasLength(2));

      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm01-w2-acc005-limited-viewer',
          fullName: 'Limited accounting viewer',
          username: 'm01-w2-acc005-limited-viewer',
          passwordHash: '',
          roleId: 'm01-w2-acc005-limited-role',
        ),
        currentRole: 'Limited accounting viewer',
        permissions: const <AppPermission>{AppPermission.accountingView},
        rememberLogin: false,
      );
      expect(store.security.canViewAccounting, isTrue);
      expect(store.security.hasPermission(AppPermission.accountingManage), isFalse);

      await tester.pumpWidget(MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const [Locale('en'), Locale('ar')],
        home: AccountingPage(store: store),
      ));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(
        tester.element(find.byType(AccountingPage)),
      );
      await tester.tap(find.text('Financial reports'));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.text('Accounting administration').last);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.text('Account mapping').last);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      expect(find.text(tr.text('account_roles_read_only')), findsOneWidget);
      final selectors = find.byType(DropdownButtonFormField<String>);
      expect(selectors, findsWidgets);
      final cashRoleSelector = tester.widget<DropdownButtonFormField<String>>(
        selectors.first,
      );
      expect(cashRoleSelector.onChanged, isNull);
      await tester.tap(selectors.first);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.text(requested.name), findsNothing);

      final after = await database.customSelect(
        "SELECT key, account_id FROM accounting_settings "
        "WHERE key IN ('role_cash_account_id', 'default_cash_account_id') "
        'ORDER BY key',
      ).get();
      expect(after.map((row) => row.data), orderedEquals(
        before.map((row) => row.data),
      ));
      expect(tester.takeException(), isNull);
    },
  );
}
