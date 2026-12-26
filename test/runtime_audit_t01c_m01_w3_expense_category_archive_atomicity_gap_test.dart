// AUD-T01C-M01-W3-EXP015-FAILURE-ATOMICITY-GAP
import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/expenses/expenses_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/expense.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

const _categoriesKey = 'expense_categories_master_v1';
const _typesKey = 'expense_types_master_v1';
const _categoryName = 'M01 W3 Used Archive Category';

Widget _page(AppStore store) => MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
      home: Scaffold(body: ExpensesPage(store: store)),
    );

Future<String?> _setting(String key) async {
  final row = await SqliteMigrationManager.database!.customSelect(
    'SELECT value FROM settings WHERE key = ?',
    variables: <Variable<Object>>[Variable<String>(key)],
  ).getSingleOrNull();
  return row?.read<String>('value');
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'used category archive fails after its category preference is persisted',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = (await tester.runAsync(() async {
        final ready = await support.readyPhase5SqliteStore();
        const permissions = <String>{AppPermission.expensesManage};
        await ready.security.applySessionUser(
          activeUser: const AppUser(
            id: 'm01-w3-exp015-atomicity-manager',
            fullName: 'Expense Catalog Manager',
            username: 'm01-w3-exp015-atomicity-manager',
            roleId: 'm01-w3-exp015-atomicity-manager',
            passwordHash: '',
            extraPermissions: permissions,
          ),
          currentRole: 'Expense Catalog Manager',
          permissions: permissions,
          rememberLogin: false,
        );
        await ready.commerce.addOrUpdateExpense(Expense(
          id: 'm01-w3-exp015-used-category-expense',
          title: 'W3 Existing Type',
          category: _categoryName,
          amount: 4.25,
          originalAmount: 4.25,
          originalCurrency: 'USD',
          date: DateTime(2030, 5, 19),
          notes: 'category used archive fixture',
          status: 'Posted',
        ));
        return ready;
      }))!;

      await tester.pumpWidget(_page(store));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(ExpensesPage)));
      final categoriesBefore = await tester.runAsync(() => _setting(_categoriesKey));
      final typesBefore = await tester.runAsync(() => _setting(_typesKey));
      final categoryRows = (jsonDecode(categoriesBefore!) as List<dynamic>)
          .whereType<Map>()
          .map((row) => Map<String, dynamic>.from(row))
          .toList(growable: false);
      expect(
        categoryRows.any((row) => row['en'] == _categoryName && row['archived'] != true),
        isTrue,
      );

      await tester.runAsync(() async {
        await SqliteMigrationManager.database!.customStatement('''
          CREATE TRIGGER m01_w3_fail_expense_type_archive_write
          BEFORE INSERT ON settings
          WHEN NEW.key = 'expense_types_master_v1'
          BEGIN
            SELECT RAISE(ABORT, 'M01 W3 injected type preference failure');
          END
        ''');
      });
      await tester.tap(find.text(tr.text('add_expense')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.byTooltip(tr.text('manage_expense_categories')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final categoryTile = find.ancestor(
        of: find.text(_categoryName).first,
        matching: find.byType(ListTile),
      );
      final deleteButton = find.descendant(
        of: categoryTile,
        matching: find.byTooltip(tr.text('delete')),
      );
      expect(deleteButton, findsOneWidget);
      await tester.tap(deleteButton);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.text(tr.text('done')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(tester.takeException(), isNotNull);

      final categoriesAfter = await tester.runAsync(() => _setting(_categoriesKey));
      final typesAfter = await tester.runAsync(() => _setting(_typesKey));
      expect(categoriesAfter, isNotNull);
      final archivedRows = (jsonDecode(categoriesAfter!) as List<dynamic>)
          .whereType<Map>()
          .map((row) => Map<String, dynamic>.from(row))
          .toList(growable: false);
      expect(
        archivedRows.any((row) => row['en'] == _categoryName && row['archived'] == true),
        isTrue,
      );
      expect(typesAfter, typesBefore);
    },
  );
}
