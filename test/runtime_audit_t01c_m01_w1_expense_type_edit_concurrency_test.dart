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
    'EXP-017.concurrency overlapping type edits preserve both type rows',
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
      final category = find.byType(DropdownButtonFormField<String>).first;
      await tester.tap(category);
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Office').last);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(tr.text('manage_expense_types')));
      await tester.pumpAndSettle();

      final rentRow = find.widgetWithText(ListTile, 'Rent');
      final stationeryRow = find.widgetWithText(ListTile, 'Stationery');
      final rentEdit = tester.widget<IconButton>(
        find.descendant(
          of: rentRow,
          matching: find.byTooltip(tr.text('edit')),
        ),
      );
      final stationeryEdit = tester.widget<IconButton>(
        find.descendant(
          of: stationeryRow,
          matching: find.byTooltip(tr.text('edit')),
        ),
      );
      rentEdit.onPressed!();
      stationeryEdit.onPressed!();
      await tester.pumpAndSettle();

      final englishName = find.byWidgetPredicate(
        (widget) =>
            widget is TextFormField &&
            widget.decoration?.labelText == tr.text('english_name'),
      );
      expect(englishName, findsNWidgets(2));
      await tester.enterText(
        englishName.last,
        'M01 W1 Stationery Concurrent Edit',
      );
      await tester.tap(find.widgetWithText(FilledButton, tr.text('save')).last);
      await tester.pumpAndSettle();

      expect(englishName, findsOneWidget);
      await tester.enterText(englishName, 'M01 W1 Rent Concurrent Edit');
      await tester.tap(find.widgetWithText(FilledButton, tr.text('save')).last);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, tr.text('done')));
      await tester.pumpAndSettle();

      final persisted = await database.customSelect(
        'SELECT value FROM settings WHERE key = ?',
        variables: const <Variable<Object>>[
          Variable<String>('expense_types_master_v1'),
        ],
      ).getSingle();
      final typeCatalog =
          jsonDecode(persisted.read<String>('value')) as Map<String, dynamic>;
      final officeTypes = typeCatalog['Office'] as List<dynamic>? ?? const [];
      final typeNames = officeTypes
          .whereType<Map>()
          .map((item) => item['en']?.toString() ?? '')
          .toList(growable: false);

      expect(typeNames, contains('M01 W1 Rent Concurrent Edit'));
      expect(typeNames, contains('M01 W1 Stationery Concurrent Edit'));
      expect(typeNames, isNot(contains('Rent')));
      expect(typeNames, isNot(contains('Stationery')));
      expect(tester.takeException(), isNull);
    },
  );
}
