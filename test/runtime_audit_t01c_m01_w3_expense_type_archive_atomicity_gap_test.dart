// AUD-T01C-M01-W3-EXP018-FAILURE-ATOMICITY-GAP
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
    'type deletion write failure leaves in-memory and durable catalog divergent',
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
            id: 'm01-w3-exp018-atomicity-manager',
            fullName: 'Expense Type Manager',
            username: 'm01-w3-exp018-atomicity-manager',
            roleId: 'm01-w3-exp018-atomicity-manager',
            passwordHash: '',
            extraPermissions: permissions,
          ),
          currentRole: 'Expense Type Manager',
          permissions: permissions,
          rememberLogin: false,
        );
        await ready.commerce.addOrUpdateExpense(Expense(
          id: 'm01-w3-exp018-existing-water',
          title: 'Water',
          category: 'Utilities',
          amount: 8,
          date: DateTime(2030, 5, 19),
          notes: 'type archive failure fixture',
        ));
        return ready;
      }))!;

      await tester.pumpWidget(_page(store));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(ExpensesPage)));
      await tester.tap(find.text(tr.text('add_expense')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final categoryField = find.byType(DropdownButtonFormField<String>).last;
      await tester.tap(categoryField);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.textContaining('Utilities').last);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.byTooltip(tr.text('manage_expense_types')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      final categoriesBefore = await tester.runAsync(() => _setting(_categoriesKey));
      final typesBefore = await tester.runAsync(() => _setting(_typesKey));
      expect(typesBefore, isNotNull);
      final storedTypes = jsonDecode(typesBefore!) as Map<String, dynamic>;
      expect(
        (storedTypes['Utilities'] as List<dynamic>)
            .whereType<Map>()
            .any((row) => row['en'] == 'Gas' && row['archived'] != true),
        isTrue,
      );
      await tester.runAsync(() async {
        await SqliteMigrationManager.database!.customStatement('''
          CREATE TRIGGER m01_w3_fail_expense_type_delete_write
          BEFORE INSERT ON settings
          WHEN NEW.key = 'expense_types_master_v1'
          BEGIN
            SELECT RAISE(ABORT, 'M01 W3 injected expense type delete failure');
          END
        ''');
      });

      final gasRow = find.ancestor(
        of: find.text('Gas'),
        matching: find.byType(ListTile),
      );
      final deleteGas = find.descendant(
        of: gasRow,
        matching: find.byTooltip(tr.text('delete')),
      );
      expect(deleteGas, findsOneWidget);
      await tester.tap(deleteGas);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.text(tr.text('done')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(tester.takeException(), isNotNull);

      final typesAfterFailure = await tester.runAsync(() => _setting(_typesKey));
      expect(typesAfterFailure, typesBefore);
      await tester.tap(find.byTooltip(tr.text('manage_expense_types')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.text('Gas'), findsNothing);

      final categoriesAfterFailure =
          await tester.runAsync(() => _setting(_categoriesKey));
      expect(categoriesAfterFailure, categoriesBefore);
      final durableTypes = jsonDecode(typesAfterFailure!) as Map<String, dynamic>;
      expect(
        (durableTypes['Utilities'] as List<dynamic>)
            .whereType<Map>()
            .any((row) => row['en'] == 'Gas' && row['archived'] != true),
        isTrue,
      );
    },
  );
}
