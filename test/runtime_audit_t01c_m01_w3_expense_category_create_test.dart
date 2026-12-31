import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/expenses/expenses_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

const _categoriesKey = 'expense_categories_master_v1';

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

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  // AUD-T01C-M01-W3-EXP012-NORMAL-CREATE
  // AUD-T01C-M01-W3-EXP012-INVALID-BOUNDARY
  // AUD-T01C-M01-W3-EXP012-PERMISSIONS
  // AUD-T01C-M01-W3-EXP012-PHYSICAL_READS_WRITES
  // AUD-T01C-M01-W3-EXP012-CROSS_MODULE
  testWidgets(
    'expense category manager creates and persists a new active category',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = (await tester.runAsync(() async {
        final ready = await support.readyPhase5SqliteStore();
        const permissions = <String>{AppPermission.expensesView};
        await ready.security.applySessionUser(
          activeUser: const AppUser(
            id: 'm01-w3-exp012-create-viewer',
            fullName: 'Expense category viewer',
            username: 'm01-w3-exp012-create-viewer',
            roleId: 'm01-w3-exp012-create-viewer',
            passwordHash: '',
            extraPermissions: permissions,
          ),
          currentRole: 'Expense category viewer',
          permissions: permissions,
          rememberLogin: false,
        );
        return ready;
      }))!;

      await tester.pumpWidget(_page(store));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(ExpensesPage)));
      final addExpense = find.widgetWithText(
        FilledButton,
        tr.text('add_expense'),
      );
      expect(tester.widget<FilledButton>(addExpense).onPressed, isNull);

      await tester.runAsync(() async {
        const permissions = <String>{AppPermission.expensesManage};
        await store.security.applySessionUser(
          activeUser: const AppUser(
            id: 'm01-w3-exp012-create-manager',
            fullName: 'Expense category manager',
            username: 'm01-w3-exp012-create-manager',
            roleId: 'm01-w3-exp012-create-manager',
            passwordHash: '',
            extraPermissions: permissions,
          ),
          currentRole: 'Expense category manager',
          permissions: permissions,
          rememberLogin: false,
        );
      });
      await tester.pumpWidget(_page(store));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.text(tr.text('add_expense')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.byTooltip(tr.text('manage_expense_categories')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.text(tr.text('add')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      final categoriesBeforeInvalidSave =
          LocalDatabaseService.getString(_categoriesKey);
      await tester.tap(find.text(tr.text('save')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.text(tr.text('required')), findsOneWidget);
      expect(
        LocalDatabaseService.getString(_categoriesKey),
        categoriesBeforeInvalidSave,
      );

      final fields = find.byType(TextFormField);
      await tester.enterText(fields.first, 'M01 W3 Created Category');
      await tester.enterText(fields.last, 'تصنيف جديد');
      await tester.tap(find.text(tr.text('save')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      expect(find.text('M01 W3 Created Category'), findsOneWidget);
      await tester.tap(find.text(tr.text('done')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final categoryDropdown =
          find.byType(DropdownButtonFormField<String>).first;
      await tester.tap(categoryDropdown);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final createdCategoryOption = find.text('M01 W3 Created Category');
      expect(createdCategoryOption, findsOneWidget);
      await tester.tap(createdCategoryOption);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      final raw = LocalDatabaseService.getString(_categoriesKey);
      expect(raw, isNotNull);
      final categories = (jsonDecode(raw!) as List<dynamic>)
          .whereType<Map>()
          .map((entry) => Map<String, dynamic>.from(entry))
          .toList(growable: false);
      expect(
        categories.where((entry) =>
            entry['en'] == 'M01 W3 Created Category' &&
            entry['archived'] != true),
        hasLength(1),
      );
      final persistedSetting = await tester.runAsync(() async =>
          SqliteMigrationManager.database!.customSelect(
            'SELECT value FROM settings WHERE key = ?',
            variables: const <Variable<Object>>[
              Variable<String>(_categoriesKey),
            ],
          ).getSingle());
      expect(persistedSetting!.read<String>('value'), raw);
      await tester.tap(find.text(tr.text('cancel')).last);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(tester.takeException(), isNull);
    },
  );
}
