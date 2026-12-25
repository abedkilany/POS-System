import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/local_database_service.dart';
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

Future<void> _setExpenseActor(AppStore store, {required bool canManage}) async {
  final permissions = canManage
      ? <String>{AppPermission.expensesManage}
      : <String>{AppPermission.expensesView};
  final id = canManage ? 'm01-w3-expense-manager' : 'm01-w3-expense-viewer';
  await store.security.applySessionUser(
    activeUser: AppUser(
      id: id,
      fullName: id,
      username: id,
      roleId: id,
      passwordHash: '',
      extraPermissions: permissions,
    ),
    currentRole: id,
    permissions: permissions,
    rememberLogin: false,
  );
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  // AUD-T01C-M01-W3-EXP015-NORMAL
  // AUD-T01C-M01-W3-EXP015-INVALID_BOUNDARY
  // AUD-T01C-M01-W3-EXP015-PERMISSIONS
  // AUD-T01C-M01-W3-EXP015-PHYSICAL_READS_WRITES
  // AUD-T01C-M01-W3-EXP015-CROSS_MODULE
  // AUD-T01C-M01-W3-EXP015-RETRY_IDEMPOTENCY
  // AUD-T01C-M01-W3-EXP012-NORMAL
  // AUD-T01C-M01-W3-EXP012-INVALID_BOUNDARY
  // AUD-T01C-M01-W3-EXP012-PERMISSIONS
  // AUD-T01C-M01-W3-EXP012-PHYSICAL_READS_WRITES
  // AUD-T01C-M01-W3-EXP012-RETRY_IDEMPOTENCY
  // AUD-T01C-M01-W3-EXP012-RESTART
  // AUD-T01C-M01-W3-EXP015-RESTART
  testWidgets(
    'category manager deletes unused entries and archives a category referenced by a saved expense',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = (await tester.runAsync(() async {
        final ready = await support.readyPhase5SqliteStore();
        await ready.commerce.addOrUpdateExpense(Expense(
          id: 'm01-w3-exp015-used-category',
          title: 'W3 Office Cost',
          category: 'Office',
          amount: 18,
          date: DateTime(2026, 1, 3),
          notes: 'Expense catalog archival witness',
        ));
        await _setExpenseActor(ready, canManage: false);
        return ready;
      }))!;

      await tester.pumpWidget(_page(store));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(ExpensesPage)));
      final addExpenseButton = find.widgetWithText(
        FilledButton,
        tr.text('add_expense'),
      );
      expect(tester.widget<FilledButton>(addExpenseButton).onPressed, isNull);
      await tester.runAsync(() => _setExpenseActor(store, canManage: true));
      await tester.pumpWidget(_page(store));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.text(tr.text('add_expense')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.byTooltip(tr.text('manage_expense_categories')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      await tester.tap(find.text(tr.text('add')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.text(tr.text('save')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.text(tr.text('required')), findsOneWidget);
      final nameFields = find.byType(TextFormField);
      await tester.enterText(nameFields.first, 'W3 Audit Category');
      await tester.enterText(nameFields.last, 'فئة الاختبار');
      await tester.tap(find.text(tr.text('save')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.text('W3 Audit Category'), findsOneWidget);

      await tester.tap(find.text(tr.text('add')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final duplicateFields = find.byType(TextFormField);
      await tester.enterText(duplicateFields.first, 'Office');
      await tester.enterText(duplicateFields.last, 'مكتب مكرر');
      await tester.tap(find.text(tr.text('save')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.text('Office'), findsOneWidget);

      await tester.tap(find.text(tr.text('done')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final afterDuplicateCategory =
          (jsonDecode(LocalDatabaseService.getString(_categoriesKey)!)
                  as List<dynamic>)
              .whereType<Map>()
              .map((item) => Map<String, dynamic>.from(item))
              .toList(growable: false);
      expect(
        afterDuplicateCategory.where((item) =>
            item['en'] == 'Office' && item['archived'] != true),
        hasLength(1),
      );
      await tester.tap(find.byTooltip(tr.text('manage_expense_categories')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      Future<void> deleteCategoryByEnglishName(String name) async {
        final categoryRow = find.ancestor(
          of: find.text(name),
          matching: find.byType(ListTile),
        );
        expect(categoryRow, findsOneWidget);
        await tester.tap(
          find.descendant(
            of: categoryRow,
            matching: find.byTooltip(tr.text('delete')),
          ),
        );
        await tester.pumpAndSettle(const Duration(milliseconds: 100));
      }

      await deleteCategoryByEnglishName('Other');
      await deleteCategoryByEnglishName('Office');
      expect(find.text('Other'), findsNothing);
      expect(find.text('Office'), findsNothing);
      await tester.tap(find.text(tr.text('done')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      final raw = LocalDatabaseService.getString(_categoriesKey);
      expect(raw, isNotNull);
      final stored = (jsonDecode(raw!) as List<dynamic>)
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList(growable: false);
      expect(stored.any((item) => item['en'] == 'Other'), isFalse);
      expect(
        stored.any((item) => item['en'] == 'W3 Audit Category'),
        isTrue,
      );
      expect(
        stored.singleWhere((item) => item['en'] == 'Office')['archived'],
        isTrue,
      );
      expect(stored.where((item) => item['en'] == 'Office'), hasLength(1));
      expect(
        store.commerce.expenses
            .singleWhere((item) => item.id == 'm01-w3-exp015-used-category')
            .category,
        'Office',
      );
      final persistedExpense = await tester.runAsync(() async =>
          SqliteMigrationManager.database!.customSelect(
            'SELECT title, category FROM expenses WHERE id = ?',
            variables: <Variable<Object>>[
              const Variable<String>('m01-w3-exp015-used-category'),
            ],
          ).getSingle());
      expect(persistedExpense!.data['title'], 'W3 Office Cost');
      expect(persistedExpense.data['category'], 'Office');

      final reopened = await tester.runAsync(() async {
        await support.shutdownPhase5SqliteStoreForTesting();
        await support.readyPhase5SqliteStore();
        final expenseRow = await SqliteMigrationManager.database!.customSelect(
          "SELECT title, category FROM expenses "
          "WHERE id = 'm01-w3-exp015-used-category'",
        ).getSingle();
        return <String, Object?>{
          'catalog': LocalDatabaseService.getString(_categoriesKey),
          'title': expenseRow.read<String>('title'),
          'category': expenseRow.read<String>('category'),
        };
      });
      final reopenedRaw = reopened!['catalog'] as String;
      final reopenedCatalog = (jsonDecode(reopenedRaw) as List<dynamic>)
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList(growable: false);
      expect(
        reopenedCatalog.singleWhere((item) => item['en'] == 'Office')['archived'],
        isTrue,
      );
      expect(reopened['title'], 'W3 Office Cost');
      expect(reopened['category'], 'Office');
      expect(tester.takeException(), isNull);
    },
  );

  // AUD-T01C-M01-W3-EXP018-NORMAL
  // AUD-T01C-M01-W3-EXP018-INVALID_BOUNDARY
  // AUD-T01C-M01-W3-EXP018-PERMISSIONS
  // AUD-T01C-M01-W3-EXP018-PHYSICAL_READS_WRITES
  // AUD-T01C-M01-W3-EXP018-CROSS_MODULE
  // AUD-T01C-M01-W3-EXP018-RETRY_IDEMPOTENCY
  // AUD-T01C-M01-W3-EXP018-RESTART
  testWidgets(
    'type manager removes an unused type and archives a type referenced by a saved expense',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = (await tester.runAsync(() async {
        final ready = await support.readyPhase5SqliteStore();
        await ready.commerce.addOrUpdateExpense(Expense(
          id: 'm01-w3-exp018-used-type',
          title: 'Water',
          category: 'Utilities',
          amount: 8,
          date: DateTime(2026, 1, 4),
          notes: 'Expense type archival witness',
        ));
        await _setExpenseActor(ready, canManage: false);
        return ready;
      }))!;

      await tester.pumpWidget(_page(store));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(ExpensesPage)));
      final addExpenseButton = find.widgetWithText(
        FilledButton,
        tr.text('add_expense'),
      );
      expect(tester.widget<FilledButton>(addExpenseButton).onPressed, isNull);
      await tester.runAsync(() => _setExpenseActor(store, canManage: true));
      await tester.pumpWidget(_page(store));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.text(tr.text('add_expense')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final categoryField = find.byType(DropdownButtonFormField<String>).last;
      await tester.tap(categoryField);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.textContaining('Utilities').last);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.byTooltip(tr.text('manage_expense_types')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      await tester.tap(find.text(tr.text('add')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final duplicateFields = find.byType(TextFormField);
      await tester.enterText(duplicateFields.first, 'Water');
      await tester.enterText(duplicateFields.last, 'مياه مكررة');
      await tester.tap(find.text(tr.text('save')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      await tester.tap(find.text(tr.text('done')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final afterDuplicateType = jsonDecode(
        LocalDatabaseService.getString(_typesKey)!,
      ) as Map<String, dynamic>;
      final persistedWaterTypes = (afterDuplicateType['Utilities'] as List<dynamic>)
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList(growable: false);
      expect(
        persistedWaterTypes.where((item) =>
            item['en'] == 'Water' && item['archived'] != true),
        hasLength(1),
      );
      await tester.tap(find.byTooltip(tr.text('manage_expense_types')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      Future<void> deleteTypeByEnglishName(String name) async {
        final typeRow = find.ancestor(
          of: find.text(name),
          matching: find.byType(ListTile),
        );
        expect(typeRow, findsOneWidget);
        await tester.tap(
          find.descendant(
            of: typeRow,
            matching: find.byTooltip(tr.text('delete')),
          ),
        );
        await tester.pumpAndSettle(const Duration(milliseconds: 100));
      }

      await deleteTypeByEnglishName('Gas');
      await deleteTypeByEnglishName('Water');
      await tester.tap(find.text(tr.text('done')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      final raw = LocalDatabaseService.getString(_typesKey);
      expect(raw, isNotNull);
      final stored = (jsonDecode(raw!) as Map<String, dynamic>)['Utilities']
          as List<dynamic>;
      final types = stored
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList(growable: false);
      expect(types.any((item) => item['en'] == 'Gas'), isFalse);
      expect(
        types.singleWhere((item) => item['en'] == 'Water')['archived'],
        isTrue,
      );
      expect(types.where((item) => item['en'] == 'Water'), hasLength(1));
      expect(
        store.commerce.expenses
            .singleWhere((item) => item.id == 'm01-w3-exp018-used-type')
            .title,
        'Water',
      );
      final persistedExpense = await tester.runAsync(() async =>
          SqliteMigrationManager.database!.customSelect(
            'SELECT title, category FROM expenses WHERE id = ?',
            variables: <Variable<Object>>[
              const Variable<String>('m01-w3-exp018-used-type'),
            ],
          ).getSingle());
      expect(persistedExpense!.data['title'], 'Water');
      expect(persistedExpense.data['category'], 'Utilities');

      final reopened = await tester.runAsync(() async {
        await support.shutdownPhase5SqliteStoreForTesting();
        await support.readyPhase5SqliteStore();
        final expenseRow = await SqliteMigrationManager.database!.customSelect(
          "SELECT title, category FROM expenses "
          "WHERE id = 'm01-w3-exp018-used-type'",
        ).getSingle();
        return <String, Object?>{
          'catalog': LocalDatabaseService.getString(_typesKey),
          'title': expenseRow.read<String>('title'),
          'category': expenseRow.read<String>('category'),
        };
      });
      final reopenedMap = jsonDecode(reopened!['catalog'] as String)
          as Map<String, dynamic>;
      final reopenedTypes = (reopenedMap['Utilities'] as List<dynamic>)
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList(growable: false);
      expect(
        reopenedTypes.singleWhere((item) => item['en'] == 'Water')['archived'],
        isTrue,
      );
      expect(reopened['title'], 'Water');
      expect(reopened['category'], 'Utilities');
      expect(tester.takeException(), isNull);
    },
  );
}
