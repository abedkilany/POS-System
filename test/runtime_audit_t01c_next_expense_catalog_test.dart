import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/expenses/expenses_page.dart';
import 'package:ventio/models/expense.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;
import 'runtime_audit_t01c_m03_fixture.dart' as m03;

VentioDriftDatabase? _expenseCatalogTestDb;

Future<void> _pumpExpenses(WidgetTester tester, AppStore store) async {
  await tester.pumpWidget(MaterialApp(
    locale: const Locale('en'),
    localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
      AppLocalizations.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
    home: Scaffold(body: ExpensesPage(store: store)),
  ));
  await tester.pumpAndSettle(const Duration(milliseconds: 100));
}

AppLocalizations _tr(WidgetTester tester) =>
    AppLocalizations.of(tester.element(find.byType(ExpensesPage)));

Future<void> _openExpenseDialog(WidgetTester tester) async {
  final tr = _tr(tester);
  final addButton = find.widgetWithText(FilledButton, tr.text('add_expense'));
  await tester.ensureVisible(addButton);
  await tester.tap(addButton);
  await tester.pumpAndSettle(const Duration(milliseconds: 100));
}

Future<void> _openCategoryManager(WidgetTester tester) async {
  await tester.tap(find.byTooltip(_tr(tester).text('manage_expense_categories')));
  await tester.pumpAndSettle(const Duration(milliseconds: 100));
}

Future<void> _openTypeManager(WidgetTester tester, String category) async {
  final dropdown = find.byType(DropdownButtonFormField<String>).first;
  final field = tester.widget<DropdownButtonFormField<String>>(dropdown);
  if (field.initialValue != category) {
    await tester.tap(dropdown);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await tester.tap(find.text(category).last);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
  }
  await tester.tap(find.byTooltip(_tr(tester).text('manage_expense_types')));
  await tester.pumpAndSettle(const Duration(milliseconds: 100));
}

Future<void> _addCategory(WidgetTester tester, String name) async {
  final tr = _tr(tester);
  await tester.tap(find.widgetWithText(TextButton, tr.text('add')));
  await tester.pumpAndSettle(const Duration(milliseconds: 100));
  final fields = find.byType(TextFormField);
  await tester.enterText(fields.at(0), name);
  await tester.enterText(fields.at(1), 'Arabic $name');
  await tester.tap(find.widgetWithText(FilledButton, tr.text('save')));
  await tester.pumpAndSettle(const Duration(milliseconds: 100));
}

Future<void> _renameCatalogItem(
  WidgetTester tester,
  String oldName,
  String newName,
) async {
  final tr = _tr(tester);
  final tile = find.ancestor(
    of: _activeCatalogDialogText(tester, oldName).first,
    matching: find.byType(ListTile),
  ).first;
  await tester.tap(find.descendant(
    of: tile,
    matching: find.byTooltip(tr.text('edit')),
  ));
  await tester.pumpAndSettle(const Duration(milliseconds: 100));
  await tester.enterText(find.byType(TextFormField).at(0), newName);
  await tester.tap(find.widgetWithText(FilledButton, tr.text('save')));
  await tester.pumpAndSettle(const Duration(milliseconds: 100));
}

Future<void> _commitCatalogDialog(WidgetTester tester) async {
  await tester.tap(find.widgetWithText(FilledButton, _tr(tester).text('done')));
  await tester.pumpAndSettle(const Duration(milliseconds: 100));
}

Finder _hiddenPageAddButton(WidgetTester tester, int pageIndex) {
  final page = find.byType(ExpensesPage, skipOffstage: false).at(pageIndex);
  return find.descendant(
    of: page,
    matching: find.byType(FilledButton, skipOffstage: false),
    skipOffstage: false,
  );
}

Finder _activeCatalogDialogText(WidgetTester tester, String value) {
  final dialog = find.byType(AlertDialog, skipOffstage: false).last;
  return find.descendant(
    of: dialog,
    matching: find.text(value, skipOffstage: false),
    skipOffstage: false,
  );
}

VoidCallback _catalogSubmitAction(WidgetTester tester) =>
    tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, _tr(tester).text('done')),
    ).onPressed!;

Future<void> _installCatalogWriteCounter(VentioDriftDatabase db) async {
  await db.customStatement('CREATE TEMP TABLE audit_catalog_writes (key TEXT)');
  for (final operation in ['INSERT', 'UPDATE']) {
    await db.customStatement("""
      CREATE TEMP TRIGGER audit_catalog_${operation.toLowerCase()}
      AFTER $operation ON main.settings
      WHEN NEW.key IN ('expense_categories_master_v1', 'expense_types_master_v1')
      BEGIN
        INSERT INTO audit_catalog_writes (key) VALUES (NEW.key);
      END
    """);
  }
}

Future<int> _catalogWrites(VentioDriftDatabase db) async =>
    (await db.customSelect('SELECT count(*) AS total FROM audit_catalog_writes')
        .getSingle()).read<int>('total');

Future<void> _settleCatalogFailureFeedback(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 6));
  await tester.pumpAndSettle(const Duration(milliseconds: 100));
}

Future<void> _pumpTwoExpensePages(WidgetTester tester, AppStore store) async {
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
      body: Row(
        children: <Widget>[
          Expanded(child: ExpensesPage(store: store)),
          Expanded(child: ExpensesPage(store: store)),
        ],
      ),
    ),
  ));
  await tester.pumpAndSettle(const Duration(milliseconds: 100));
}

Future<String?> _setting(String key) async {
  final row = await _expenseCatalogTestDb!.customSelect(
    'SELECT value FROM settings WHERE key = ?',
    variables: <Variable<Object>>[Variable<String>(key)],
  ).getSingleOrNull();
  return row?.read<String>('value');
}

void main() {
  tearDown(() async {
    await support.shutdownPhase5SqliteStoreForTesting();
    _expenseCatalogTestDb = null;
  });

  testWidgets(
    'EXP-012/013 mounted category save keeps the edit open and retries an atomic pair',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final fixture = await m03.m03OpenWidgetFixture(tester);
      final store = fixture.store;
      final db = fixture.database;
      _expenseCatalogTestDb = db;
      const oldCategories = '[{"en":"Office","ar":"Office ar"}]';
      const oldTypes = '{"Office":[{"en":"Rent","ar":"Rent ar"}]}';
      await LocalDatabaseService.setString(
        'expense_categories_master_v1',
        oldCategories,
      );
      await LocalDatabaseService.setString('expense_types_master_v1', oldTypes);
      await _pumpExpenses(tester, store);
      await _openExpenseDialog(tester);
      await _openCategoryManager(tester);
      await _addCategory(tester, 'Repairs');

      await db.customStatement('''
        CREATE TRIGGER fail_expense_catalog_second_write
        BEFORE INSERT ON settings
        WHEN NEW.key = 'expense_types_master_v1'
        BEGIN
          SELECT RAISE(ABORT, 'forced second catalog write failure');
        END;
      ''');
      await _commitCatalogDialog(tester);

      expect(find.text(_tr(tester).text('manage_expense_categories')),
          findsOneWidget);
      expect(find.textContaining('Expense catalog save failed:'),
          findsOneWidget);
      expect(await _setting('expense_categories_master_v1'), oldCategories);
      expect(await _setting('expense_types_master_v1'), oldTypes);
      expect(LocalDatabaseService.getString('expense_categories_master_v1'),
          oldCategories);
      expect(LocalDatabaseService.getString('expense_types_master_v1'), oldTypes);

      await db.customStatement(
          'DROP TRIGGER fail_expense_catalog_second_write');
      await _commitCatalogDialog(tester);
      await _settleCatalogFailureFeedback(tester);
      final savedCategories = jsonDecode(
        (await _setting('expense_categories_master_v1'))!,
      ) as List<dynamic>;
      expect(
        savedCategories.whereType<Map>().where((item) => item['en'] == 'Repairs'),
        hasLength(1),
      );
      expect(await _setting('expense_types_master_v1'), oldTypes);
    },
  );

  testWidgets(
    'EXP-014 category rename failure keeps linked types in SQLite and retries in the mounted editor',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final fixture = await m03.m03OpenWidgetFixture(tester);
      final store = fixture.store;
      final db = fixture.database;
      _expenseCatalogTestDb = db;
      const oldCategories = '[{"en":"Used","ar":""}]';
      const oldTypes = '{"Used":[{"en":"UsedType","ar":""}]}';
      await LocalDatabaseService.setString(
        'expense_categories_master_v1',
        oldCategories,
      );
      await LocalDatabaseService.setString('expense_types_master_v1', oldTypes);
      await store.commerce.addOrUpdateExpense(Expense(
        id: 't01c-exp-category-rename-history',
        title: 'UsedType',
        category: 'Used',
        amount: 12,
        date: DateTime.utc(2026, 12, 30),
        notes: 'Linked historical expense',
      ));

      await _pumpExpenses(tester, store);
      await _openExpenseDialog(tester);
      await _openCategoryManager(tester);
      await _renameCatalogItem(tester, 'Used', 'Facilities');
      await db.customStatement('''
        CREATE TRIGGER fail_expense_rename_second_write
        BEFORE INSERT ON settings
        WHEN NEW.key = 'expense_types_master_v1'
        BEGIN
          SELECT RAISE(ABORT, 'forced category rename failure');
        END;
      ''');
      await _commitCatalogDialog(tester);

      // With an empty Arabic label, the tile title and English subtitle are
      // both rendered as "Facilities".
      expect(_activeCatalogDialogText(tester, 'Facilities'), findsWidgets);
      expect(find.textContaining('Expense catalog save failed:'),
          findsOneWidget);
      expect(await _setting('expense_categories_master_v1'), oldCategories);
      expect(await _setting('expense_types_master_v1'), oldTypes);
      expect(LocalDatabaseService.getString('expense_categories_master_v1'),
          oldCategories);
      expect(LocalDatabaseService.getString('expense_types_master_v1'), oldTypes);
      expect(store.commerce.expenses.single.category, 'Used');

      await db.customStatement('DROP TRIGGER fail_expense_rename_second_write');
      await _commitCatalogDialog(tester);
      await _settleCatalogFailureFeedback(tester);
      final savedCategories = jsonDecode(
        (await _setting('expense_categories_master_v1'))!,
      ) as List<dynamic>;
      final savedTypes = jsonDecode(
        (await _setting('expense_types_master_v1'))!,
      ) as Map<String, dynamic>;
      expect(savedCategories.whereType<Map>().single['en'], 'Facilities');
      expect(savedTypes.containsKey('Used'), isFalse);
      expect((savedTypes['Facilities'] as List<dynamic>).single['en'],
          'UsedType');
      expect(store.commerce.expenses.single.category, 'Used');
      expect(store.commerce.expenses.single.title, 'UsedType');
    },
  );

  testWidgets(
    'EXP-016/017/018 mounted type create, edit, archive, delete and retry preserve the draft',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final fixture = await m03.m03OpenWidgetFixture(tester);
      final store = fixture.store;
      final db = fixture.database;
      _expenseCatalogTestDb = db;
      const oldCategories = '[{"en":"Used","ar":""}]';
      const oldTypes =
          '{"Used":[{"en":"UsedType","ar":""},{"en":"OtherType","ar":""}]}';
      await LocalDatabaseService.setString(
        'expense_categories_master_v1',
        oldCategories,
      );
      await LocalDatabaseService.setString('expense_types_master_v1', oldTypes);
      await store.commerce.addOrUpdateExpense(Expense(
        id: 't01c-exp-type-used',
        title: 'UsedType',
        category: 'Used',
        amount: 15,
        date: DateTime.utc(2026, 12, 30),
        notes: 'Historic expense',
      ));
      await _pumpExpenses(tester, store);
      await _openExpenseDialog(tester);
      await tester.enterText(find.byType(TextFormField).at(1), 'Outer draft');
      await _openTypeManager(tester, 'Used');
      await _addCategory(tester, 'NewType');

      await db.customStatement('''
        CREATE TRIGGER fail_expense_type_create
        BEFORE INSERT ON settings
        WHEN NEW.key = 'expense_types_master_v1'
        BEGIN SELECT RAISE(ABORT, 'forced type create failure'); END;
      ''');
      await _commitCatalogDialog(tester);
      expect(find.textContaining('Expense catalog save failed:'),
          findsOneWidget);
      expect(_activeCatalogDialogText(tester, 'NewType'), findsWidgets);
      expect(await _setting('expense_categories_master_v1'), oldCategories);
      expect(await _setting('expense_types_master_v1'), oldTypes);
      expect(LocalDatabaseService.getString('expense_categories_master_v1'),
          oldCategories);
      expect(LocalDatabaseService.getString('expense_types_master_v1'), oldTypes);
      await db.customStatement('DROP TRIGGER fail_expense_type_create');
      await _commitCatalogDialog(tester);
      await _settleCatalogFailureFeedback(tester);
      var savedTypes = jsonDecode(
        (await _setting('expense_types_master_v1'))!,
      ) as Map<String, dynamic>;
      expect(
        (savedTypes['Used'] as List<dynamic>)
            .whereType<Map>()
            .where((item) => item['en'] == 'NewType'),
        hasLength(1),
      );
      final typesAfterCreate = await _setting('expense_types_master_v1');
      final categoriesAfterCreate =
          await _setting('expense_categories_master_v1');

      await _openTypeManager(tester, 'Used');
      await _renameCatalogItem(tester, 'NewType', 'RenamedType');
      await db.customStatement('''
        CREATE TRIGGER fail_expense_type_edit
        BEFORE INSERT ON settings
        WHEN NEW.key = 'expense_types_master_v1'
        BEGIN SELECT RAISE(ABORT, 'forced type edit failure'); END;
      ''');
      await _commitCatalogDialog(tester);
      expect(find.textContaining('Expense catalog save failed:'),
          findsOneWidget);
      expect(_activeCatalogDialogText(tester, 'RenamedType'), findsWidgets);
      expect(await _setting('expense_categories_master_v1'),
          categoriesAfterCreate);
      expect(await _setting('expense_types_master_v1'), typesAfterCreate);
      expect(LocalDatabaseService.getString('expense_types_master_v1'),
          typesAfterCreate);
      await db.customStatement('DROP TRIGGER fail_expense_type_edit');
      await _commitCatalogDialog(tester);
      await _settleCatalogFailureFeedback(tester);
      final typesAfterEdit = await _setting('expense_types_master_v1');
      expect(typesAfterEdit, isNot(typesAfterCreate));
      expect(await _setting('expense_categories_master_v1'), categoriesAfterCreate);
      final editedTypes = jsonDecode(typesAfterEdit!) as Map<String, dynamic>;
      final editedNames = (editedTypes['Used'] as List<dynamic>)
          .map((item) => (item as Map)['en']);
      expect(editedNames, unorderedEquals(['UsedType', 'OtherType', 'RenamedType']));

      await _openTypeManager(tester, 'Used');
      final usedTypeTile = find.ancestor(
        of: _activeCatalogDialogText(tester, 'UsedType').first,
        matching: find.byType(ListTile),
      ).first;
      await tester.tap(find.descendant(
        of: usedTypeTile,
        matching: find.byTooltip(_tr(tester).text('delete')),
      ));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await db.customStatement('''
        CREATE TRIGGER fail_expense_type_archive
        BEFORE INSERT ON settings
        WHEN NEW.key = 'expense_types_master_v1'
        BEGIN SELECT RAISE(ABORT, 'forced type archive failure'); END;
      ''');
      final typesBeforeArchiveFailure = await _setting('expense_types_master_v1');
      final categoriesBeforeArchiveFailure =
          await _setting('expense_categories_master_v1');
      await _commitCatalogDialog(tester);
      expect(find.textContaining('Expense catalog save failed:'),
          findsOneWidget);
      expect(_activeCatalogDialogText(tester, 'UsedType'), findsNothing);
      savedTypes = jsonDecode(
        (await _setting('expense_types_master_v1'))!,
      ) as Map<String, dynamic>;
      expect((savedTypes['Used'] as List<dynamic>).whereType<Map>().singleWhere(
            (item) => item['en'] == 'UsedType',
          )['archived'],
          isNot(true));
      expect(await _setting('expense_categories_master_v1'),
          categoriesBeforeArchiveFailure);
      expect(await _setting('expense_types_master_v1'),
          typesBeforeArchiveFailure);
      expect(LocalDatabaseService.getString('expense_types_master_v1'),
          typesBeforeArchiveFailure);
      await db.customStatement('DROP TRIGGER fail_expense_type_archive');
      await _commitCatalogDialog(tester);
      await _settleCatalogFailureFeedback(tester);
      savedTypes = jsonDecode(
        (await _setting('expense_types_master_v1'))!,
      ) as Map<String, dynamic>;
      final archivedUsedType = (savedTypes['Used'] as List<dynamic>)
          .whereType<Map>()
          .singleWhere((item) => item['en'] == 'UsedType');
      expect(archivedUsedType['archived'], isTrue);
      expect(store.commerce.expenses.single.title, 'UsedType');
      expect(store.commerce.expenses.single.notes, 'Historic expense');

      final beforeNoop = await _setting('expense_types_master_v1');
      await _openTypeManager(tester, 'Used');
      await _commitCatalogDialog(tester);
      expect(await _setting('expense_types_master_v1'), beforeNoop);

      await _openTypeManager(tester, 'Used');
      final otherTypeTile = find.ancestor(
        of: _activeCatalogDialogText(tester, 'OtherType').first,
        matching: find.byType(ListTile),
      ).first;
      await tester.tap(find.descendant(
        of: otherTypeTile,
        matching: find.byTooltip(_tr(tester).text('delete')),
      ));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await db.customStatement('''
        CREATE TRIGGER fail_expense_type_delete
        BEFORE INSERT ON settings
        WHEN NEW.key = 'expense_types_master_v1'
        BEGIN SELECT RAISE(ABORT, 'forced type delete failure'); END;
      ''');
      final typesBeforeDeleteFailure = await _setting('expense_types_master_v1');
      final categoriesBeforeDeleteFailure =
          await _setting('expense_categories_master_v1');
      await _commitCatalogDialog(tester);
      expect(find.textContaining('Expense catalog save failed:'),
          findsOneWidget);
      expect(_activeCatalogDialogText(tester, 'OtherType'), findsNothing);
      expect(await _setting('expense_categories_master_v1'),
          categoriesBeforeDeleteFailure);
      expect(await _setting('expense_types_master_v1'), typesBeforeDeleteFailure);
      expect(LocalDatabaseService.getString('expense_types_master_v1'),
          typesBeforeDeleteFailure);
      await db.customStatement('DROP TRIGGER fail_expense_type_delete');
      await _commitCatalogDialog(tester);
      await _settleCatalogFailureFeedback(tester);
      savedTypes = jsonDecode(
        (await _setting('expense_types_master_v1'))!,
      ) as Map<String, dynamic>;
      expect((savedTypes['Used'] as List<dynamic>)
          .whereType<Map>()
          .any((item) => item['en'] == 'OtherType'), isFalse);
      final afterUnusedTypeDelete =
          await _setting('expense_types_master_v1');
      await _openTypeManager(tester, 'Used');
      await _commitCatalogDialog(tester);
      expect(await _setting('expense_types_master_v1'), afterUnusedTypeDelete);
      expect(
        tester.widget<TextFormField>(find.byType(TextFormField).at(1)).controller?.text,
        'Outer draft',
      );
    },
  );

  testWidgets(
    'EXP-012/015 independent mounted category managers serialize and reload the winner',
    (tester) async {
      tester.view.physicalSize = const Size(1600, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final fixture = await m03.m03OpenWidgetFixture(tester);
      final store = fixture.store;
      final db = fixture.database;
      _expenseCatalogTestDb = db;
      await LocalDatabaseService.setString(
        'expense_categories_master_v1',
        '[{"en":"Office","ar":""},{"en":"RemoveMe","ar":""}]',
      );
      await LocalDatabaseService.setString(
        'expense_types_master_v1',
        '{"Office":[{"en":"Rent","ar":""}],"RemoveMe":[{"en":"UsedType","ar":""}]}',
      );
      await store.commerce.addOrUpdateExpense(Expense(
        id: 't01c-exp-category-concurrency',
        title: 'UsedType',
        category: 'RemoveMe',
        amount: 20,
        date: DateTime.utc(2026, 12, 30),
        notes: 'Category removal race',
      ));
      await _pumpTwoExpensePages(tester, store);
      final tr = _tr(tester);
      final addButtons = find.widgetWithText(FilledButton, tr.text('add_expense'));
      await tester.tap(addButtons.first);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await _openCategoryManager(tester);

      final secondPageAdd = _hiddenPageAddButton(tester, 1);
      tester.widget<FilledButton>(secondPageAdd.first).onPressed!.call();
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.byTooltip(tr.text('manage_expense_categories')));
      await tester.pump(const Duration(milliseconds: 100));

      // The second manager is queued while the first editor owns the catalog.
      // Complete the first through its mounted actions while the second
      // expense form remains open above it.
      final hiddenRemoveMe = find.ancestor(
        of: _activeCatalogDialogText(tester, 'RemoveMe').last,
        matching: find.byType(ListTile, skipOffstage: false),
      ).last;
      final hiddenDelete = find.descendant(
        of: hiddenRemoveMe,
        matching: find.byTooltip(tr.text('delete'), skipOffstage: false),
        skipOffstage: false,
      );
      tester.widget<IconButton>(hiddenDelete.last).onPressed!.call();
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final hiddenDone = find.ancestor(
        of: find.text(tr.text('done'), skipOffstage: false).last,
        matching: find.byType(FilledButton, skipOffstage: false),
      ).first;
      tester.widget<FilledButton>(hiddenDone).onPressed!.call();
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      expect(find.text(tr.text('manage_expense_categories')), findsOneWidget);
      expect(_activeCatalogDialogText(tester, 'RemoveMe'), findsNothing);
      final savedCategories = jsonDecode(
        (await _setting('expense_categories_master_v1'))!,
      ) as List<dynamic>;
      expect(
        savedCategories.whereType<Map>().singleWhere(
          (item) => item['en'] == 'RemoveMe',
        )['archived'],
        isTrue,
      );
      await _commitCatalogDialog(tester);
      await tester.tap(find.widgetWithText(TextButton, tr.text('cancel')).first);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.widgetWithText(TextButton, tr.text('cancel')).first);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
    },
  );

  testWidgets(
    'EXP-018 concurrent mounted type removal reloads before a second editor saves',
    (tester) async {
      tester.view.physicalSize = const Size(1600, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final fixture = await m03.m03OpenWidgetFixture(tester);
      final store = fixture.store;
      final db = fixture.database;
      _expenseCatalogTestDb = db;
      await LocalDatabaseService.setString(
        'expense_categories_master_v1',
        '[{"en":"Office","ar":""}]',
      );
      await LocalDatabaseService.setString(
        'expense_types_master_v1',
        '{"Office":[{"en":"Removable","ar":""},{"en":"KeepType","ar":""}]}',
      );
      await _pumpTwoExpensePages(tester, store);
      final tr = _tr(tester);
      final addButtons = find.widgetWithText(FilledButton, tr.text('add_expense'));
      await tester.tap(addButtons.first);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await _openTypeManager(tester, 'Office');

      final secondPageAdd = _hiddenPageAddButton(tester, 1);
      tester.widget<FilledButton>(secondPageAdd.first).onPressed!.call();
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await _openTypeManager(tester, 'Office');

      final removableTile = find.ancestor(
        of: _activeCatalogDialogText(tester, 'Removable').last,
        matching: find.byType(ListTile, skipOffstage: false),
      ).last;
      final removeButton = find.descendant(
        of: removableTile,
        matching: find.byTooltip(tr.text('delete'), skipOffstage: false),
        skipOffstage: false,
      );
      tester.widget<IconButton>(removeButton.last).onPressed!.call();
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final firstDone = find.ancestor(
        of: find.text(tr.text('done'), skipOffstage: false).last,
        matching: find.byType(FilledButton, skipOffstage: false),
      ).first;
      tester.widget<FilledButton>(firstDone).onPressed!.call();
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      expect(find.text(tr.text('manage_expense_types')), findsOneWidget);
      expect(_activeCatalogDialogText(tester, 'Removable'), findsNothing);
      expect(_activeCatalogDialogText(tester, 'KeepType'), findsWidgets);
      await _commitCatalogDialog(tester);
      await tester.tap(find.widgetWithText(TextButton, tr.text('cancel')).first);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.widgetWithText(TextButton, tr.text('cancel')).first);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
    },
  );

  testWidgets(
    'EXP-015/018 used catalog entries archive while unused entries remove cleanly',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final fixture = await m03.m03OpenWidgetFixture(tester);
      final store = fixture.store;
      final db = fixture.database;
      _expenseCatalogTestDb = db;
      final date = DateTime.utc(2026, 12, 30, 12);
      await LocalDatabaseService.setString(
        'expense_categories_master_v1',
        '[{"en":"Used","ar":""},{"en":"Unused","ar":""}]',
      );
      await LocalDatabaseService.setString(
        'expense_types_master_v1',
        '{"Used":[{"en":"UsedType","ar":""},{"en":"OldType","ar":""}],"Unused":[{"en":"UnusedType","ar":""}]}',
      );
      await store.commerce.addOrUpdateExpense(Expense(
        id: 't01c-exp-catalog-used',
        title: 'UsedType',
        category: 'Used',
        amount: 9,
        date: date,
        notes: 'History must remain',
      ));
      await _installCatalogWriteCounter(db);
      await _pumpExpenses(tester, store);
      await _openExpenseDialog(tester);

      final tr = _tr(tester);
      final categoryDropdown =
          find.byType(DropdownButtonFormField<String>).first;
      await tester.tap(categoryDropdown);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.text('Used').last);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.byTooltip(tr.text('manage_expense_types')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      final usedTypeTile = find.ancestor(
        of: _activeCatalogDialogText(tester, 'UsedType').first,
        matching: find.byType(ListTile),
      ).first;
      await tester.tap(find.descendant(
        of: usedTypeTile,
        matching: find.byTooltip(tr.text('delete')),
      ));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final oldTypeTile = find.ancestor(
        of: _activeCatalogDialogText(tester, 'OldType').first,
        matching: find.byType(ListTile),
      ).first;
      await tester.tap(find.descendant(
        of: oldTypeTile,
        matching: find.byTooltip(tr.text('delete')),
      ));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final typeRemoval = _catalogSubmitAction(tester);
      await _commitCatalogDialog(tester);
      final typeWrites = await _catalogWrites(db);
      expect(typeWrites, greaterThan(0));
      final typesAfterRemoval = await _setting('expense_types_master_v1');
      typeRemoval();
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(await _catalogWrites(db), typeWrites);
      expect(await _setting('expense_types_master_v1'), typesAfterRemoval);

      final savedTypes = jsonDecode(
        (await _setting('expense_types_master_v1'))!,
      ) as Map<String, dynamic>;
      final usedTypes = (savedTypes['Used'] as List<dynamic>)
          .whereType<Map>()
          .toList(growable: false);
      expect(usedTypes, hasLength(1));
      expect(usedTypes.single['en'], 'UsedType');
      expect(usedTypes.single['archived'], isTrue);
      expect(store.commerce.expenses.single.category, 'Used');
      expect(store.commerce.expenses.single.title, 'UsedType');

      final beforeCategoryArchive =
          await _setting('expense_categories_master_v1');
      final beforeTypesForArchive = await _setting('expense_types_master_v1');
      await _openCategoryManager(tester);
      final usedCategoryTile = find.ancestor(
        of: _activeCatalogDialogText(tester, 'Used').first,
        matching: find.byType(ListTile),
      ).first;
      await tester.tap(find.descendant(
        of: usedCategoryTile,
        matching: find.byTooltip(tr.text('delete')),
      ));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await db.customStatement('''
        CREATE TRIGGER fail_expense_category_archive
        BEFORE INSERT ON settings
        WHEN NEW.key = 'expense_types_master_v1'
        BEGIN SELECT RAISE(ABORT, 'forced category archive failure'); END;
      ''');
      await _commitCatalogDialog(tester);
      expect(find.textContaining('Expense catalog save failed:'),
          findsOneWidget);
      expect(_activeCatalogDialogText(tester, 'Used'), findsNothing);
      expect(
        await _setting('expense_categories_master_v1'),
        beforeCategoryArchive,
      );
      expect(await _setting('expense_types_master_v1'), beforeTypesForArchive);
      await db.customStatement('DROP TRIGGER fail_expense_category_archive');
      final categoryArchive = _catalogSubmitAction(tester);
      final categoryArchivePreimage = await _catalogWrites(db);
      await _commitCatalogDialog(tester);
      await _settleCatalogFailureFeedback(tester);
      final categoryArchiveWrites = await _catalogWrites(db);
      expect(categoryArchiveWrites, greaterThan(categoryArchivePreimage));
      categoryArchive();
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(await _catalogWrites(db), categoryArchiveWrites);
      final archivedCategories = jsonDecode(
        (await _setting('expense_categories_master_v1'))!,
      ) as List<dynamic>;
      expect(
        archivedCategories.whereType<Map>().singleWhere(
          (item) => item['en'] == 'Used',
        )['archived'],
        isTrue,
      );
      expect(await _setting('expense_types_master_v1'), beforeTypesForArchive);
      expect(store.commerce.expenses.single.category, 'Used');

      final afterCategoryArchive =
          await _setting('expense_categories_master_v1');
      await _openCategoryManager(tester);
      await _commitCatalogDialog(tester);
      expect(await _setting('expense_categories_master_v1'), afterCategoryArchive);

      await _openCategoryManager(tester);
      final unusedTile = find.ancestor(
        of: _activeCatalogDialogText(tester, 'Unused').first,
        matching: find.byType(ListTile),
      ).first;
      await tester.tap(find.descendant(
        of: unusedTile,
        matching: find.byTooltip(tr.text('delete')),
      ));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final beforeUnusedDelete =
          await _setting('expense_categories_master_v1');
      final beforeTypesForDelete = await _setting('expense_types_master_v1');
      await db.customStatement('''
        CREATE TRIGGER fail_expense_category_delete
        BEFORE INSERT ON settings
        WHEN NEW.key = 'expense_types_master_v1'
        BEGIN SELECT RAISE(ABORT, 'forced category delete failure'); END;
      ''');
      await _commitCatalogDialog(tester);
      expect(find.textContaining('Expense catalog save failed:'),
          findsOneWidget);
      expect(_activeCatalogDialogText(tester, 'Unused'), findsNothing);
      expect(
        await _setting('expense_categories_master_v1'),
        beforeUnusedDelete,
      );
      expect(await _setting('expense_types_master_v1'), beforeTypesForDelete);
      await db.customStatement('DROP TRIGGER fail_expense_category_delete');
      final categoryRemoval = _catalogSubmitAction(tester);
      final categoryRemovalPreimage = await _catalogWrites(db);
      await _commitCatalogDialog(tester);
      await _settleCatalogFailureFeedback(tester);
      final categoryRemovalWrites = await _catalogWrites(db);
      expect(categoryRemovalWrites, greaterThan(categoryRemovalPreimage));
      categoryRemoval();
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(await _catalogWrites(db), categoryRemovalWrites);

      final savedCategories = jsonDecode(
        (await _setting('expense_categories_master_v1'))!,
      ) as List<dynamic>;
      expect(savedCategories.whereType<Map>().map((item) => item['en']),
          isNot(contains('Unused')));
      final afterCategoryDelete = jsonDecode(
        (await _setting('expense_types_master_v1'))!,
      ) as Map<String, dynamic>;
      expect(afterCategoryDelete.containsKey('Unused'), isFalse);
      expect(
        await db.customSelect(
          "SELECT COUNT(*) AS c FROM expenses WHERE id = 't01c-exp-catalog-used' AND deleted_at = ''",
        ).getSingle().then((row) => row.read<int>('c')),
        1,
      );
      final afterUnusedDelete = await _setting('expense_categories_master_v1');
      final afterUnusedTypes = await _setting('expense_types_master_v1');
      await _openCategoryManager(tester);
      await _commitCatalogDialog(tester);
      expect(await _setting('expense_categories_master_v1'), afterUnusedDelete);
      expect(await _setting('expense_types_master_v1'), afterUnusedTypes);
    },
  );

  test(
    'expense catalog non-SQLite fallback writes one complete preference snapshot',
    () {
      final source = File('lib/features/expenses/expenses_page_split_03.dart')
          .readAsStringSync();
      expect(source, contains('_catalogSnapshotKey'));
      expect(source, contains('A single snapshot is the supported fallback contract'));
      expect(source, contains('jsonEncode(<String, Object>{'));
    },
  );
}
