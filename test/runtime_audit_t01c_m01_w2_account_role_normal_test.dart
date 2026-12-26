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
    'AUD-T01C-M01-W2-ACC005-NORMAL authorized actor updates cash role from Accounting page',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);

      final store = await support.readyPhase5SqliteStore();
      final requested = await AccountingService.createAccount(
        code: 'M01-W2-ACC005-NORMAL',
        name: 'M01 W2 normal role target',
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
          id: 'm01-w2-acc005-authorized-accountant',
          fullName: 'Authorized accountant',
          username: 'm01-w2-acc005-authorized-accountant',
          passwordHash: '',
          roleId: 'm01-w2-acc005-accounting-manager',
        ),
        currentRole: 'Authorized accountant',
        permissions: const <AppPermission>{
          AppPermission.accountingView,
          AppPermission.accountingManage,
        },
        rememberLogin: false,
      );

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
      await tester.tap(find.text('Financial reports'));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.text('Accounting administration').last);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.text('Account mapping').last);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      final selectors = find.byType(DropdownButtonFormField<String>);
      expect(selectors, findsWidgets);
      expect(
        tester.widget<DropdownButtonFormField<String>>(selectors.first).onChanged,
        isNotNull,
      );
      await tester.tap(selectors.first);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final requestedOption = find.text('${requested.code} • ${requested.name}');
      expect(requestedOption, findsOneWidget);
      await tester.tap(requestedOption);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      final persisted = await database.customSelect(
        "SELECT key, account_id FROM accounting_settings "
        "WHERE key IN ('role_cash_account_id', 'default_cash_account_id') "
        'ORDER BY key',
      ).get();
      expect(persisted, hasLength(2));
      expect(
        persisted.map((row) => row.data),
        orderedEquals(<Map<String, Object?>>[
          <String, Object?>{
            'key': 'default_cash_account_id',
            'account_id': requested.id,
          },
          <String, Object?>{
            'key': 'role_cash_account_id',
            'account_id': requested.id,
          },
        ]),
      );
      expect(tester.takeException(), isNull);
    },
  );
}
