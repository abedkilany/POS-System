import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/features/expenses/expenses_page.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'EXP-014.concurrency overlapping category edits preserve both catalogs',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      final database = SqliteMigrationManager.database!;
      await tester.pumpWidget(MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const [Locale('en'), Locale('ar')],
        home: Scaffold(body: ExpensesPage(store: store)),
      ));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(ExpensesPage)));
      await tester.tap(
        find.widgetWithText(FilledButton, tr.text('add_expense')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(tr.text('manage_expense_categories')));
      await tester.pumpAndSettle();

      final officeRow = find.widgetWithText(ListTile, 'Office');
      final utilitiesRow = find.widgetWithText(ListTile, 'Utilities');
      final officeEdit = tester.widget<IconButton>(
        find.descendant(
          of: officeRow,
          matching: find.byTooltip(tr.text('edit')),
        ),
      );
      final utilitiesEdit = tester.widget<IconButton>(
        find.descendant(
          of: utilitiesRow,
          matching: find.byTooltip(tr.text('edit')),
        ),
      );
      officeEdit.onPressed!();
      utilitiesEdit.onPressed!();
      await tester.pumpAndSettle();

      final englishName = find.byWidgetPredicate(
        (widget) =>
            widget is TextFormField &&
            widget.decoration?.labelText == tr.text('english_name'),
      );
      expect(englishName, findsNWidgets(2));
      await tester.enterText(
        englishName.last,
        'M01 W1 Utilities Concurrent Edit',
      );
      await tester.tap(find.widgetWithText(FilledButton, tr.text('save')).last);
      await tester.pumpAndSettle();

      expect(englishName, findsOneWidget);
      await tester.enterText(englishName, 'M01 W1 Office Concurrent Edit');
      await tester.tap(find.widgetWithText(FilledButton, tr.text('save')).last);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, tr.text('done')));
      await tester.pumpAndSettle();

      final savedCategories = await database.customSelect(
        'SELECT value FROM settings WHERE key = ?',
        variables: const <Variable<Object>>[
          Variable<String>('expense_categories_master_v1'),
        ],
      ).getSingle();
      final savedTypes = await database.customSelect(
        'SELECT value FROM settings WHERE key = ?',
        variables: const <Variable<Object>>[
          Variable<String>('expense_types_master_v1'),
        ],
      ).getSingle();
      final categoryNames =
          (jsonDecode(savedCategories.read<String>('value')) as List)
              .whereType<Map>()
              .map((item) => item['en']?.toString() ?? '')
              .toList(growable: false);
      final typesByCategory =
          jsonDecode(savedTypes.read<String>('value')) as Map<String, dynamic>;
      final editedOfficeTypes =
          typesByCategory['M01 W1 Office Concurrent Edit'] as List<dynamic>? ??
              const [];
      final editedUtilitiesTypes =
          typesByCategory['M01 W1 Utilities Concurrent Edit']
              as List<dynamic>? ??
          const [];

      expect(categoryNames, contains('M01 W1 Office Concurrent Edit'));
      expect(categoryNames, contains('M01 W1 Utilities Concurrent Edit'));
      expect(categoryNames, isNot(contains('Office')));
      expect(categoryNames, isNot(contains('Utilities')));
      expect(
        editedOfficeTypes.whereType<Map>().map((item) => item['en']),
        contains('Rent'),
      );
      expect(
        editedUtilitiesTypes.whereType<Map>().map((item) => item['en']),
        contains('Electricity'),
      );
      expect(tester.takeException(), isNull);
    },
  );
}
