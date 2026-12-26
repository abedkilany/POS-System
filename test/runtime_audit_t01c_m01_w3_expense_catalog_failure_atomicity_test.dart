// AUD-T01C-M01-W3-EXP012-FAILURE-ATOMICITY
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
    'failure on the second catalog preference write leaves a partial category update',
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
            id: 'm01-w3-exp012-atomicity-manager',
            fullName: 'Expense Catalog Manager',
            username: 'm01-w3-exp012-atomicity-manager',
            roleId: 'm01-w3-exp012-atomicity-manager',
            passwordHash: '',
            extraPermissions: permissions,
          ),
          currentRole: 'Expense Catalog Manager',
          permissions: permissions,
          rememberLogin: false,
        );
        return ready;
      }))!;

      await tester.pumpWidget(_page(store));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(ExpensesPage)));
      final categoriesBefore = await tester.runAsync(() => _setting(_categoriesKey));
      final typesBefore = await tester.runAsync(() => _setting(_typesKey));
      await tester.runAsync(() async {
        await SqliteMigrationManager.database!.customStatement('''
          CREATE TRIGGER m01_w3_fail_expense_type_catalog_write
          BEFORE INSERT ON settings
          WHEN NEW.key = 'expense_types_master_v1'
          BEGIN
            SELECT RAISE(ABORT, 'M01 W3 injected expense type preference failure');
          END
        ''');
      });

      await tester.tap(find.text(tr.text('add_expense')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.byTooltip(tr.text('manage_expense_categories')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.text(tr.text('add')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final fields = find.byType(TextFormField);
      await tester.enterText(fields.first, 'M01 W3 Partial Category');
      await tester.enterText(fields.last, 'تصنيف جزئي');
      await tester.tap(find.text(tr.text('save')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.text(tr.text('done')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      final injectedFailure = tester.takeException();
      expect(injectedFailure, isNotNull);
      final categoriesAfter = await tester.runAsync(() => _setting(_categoriesKey));
      final typesAfter = await tester.runAsync(() => _setting(_typesKey));
      expect(categoriesAfter, isNotNull);
      expect(categoriesAfter, isNot(categoriesBefore));
      final decodedCategories = (jsonDecode(categoriesAfter!) as List<dynamic>)
          .whereType<Map>()
          .map((row) => Map<String, dynamic>.from(row))
          .toList(growable: false);
      expect(
        decodedCategories.any((row) => row['en'] == 'M01 W3 Partial Category'),
        isTrue,
      );
      expect(typesAfter, typesBefore);
    },
  );
}
