import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/features/expenses/expenses_page.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  testWidgets(
    'AUD-T01C-R17-A01-W2-EXP017 type catalog late write rolls back and retries',
    (tester) async {
      m03UseWideView(tester);
      final fixture = await m03OpenWidgetFixture(tester);
      final db = fixture.database;
      const categoriesKey = 'expense_categories_master_v1';
      const typesKey = 'expense_types_master_v1';
      const categoriesBefore = '[{"en":"Office","ar":""}]';
      const typesBefore = '{"Office":[{"en":"Rent","ar":""}]}';
      await LocalDatabaseService.setScalarStringsAtomically(
        const <String, String>{
          categoriesKey: categoriesBefore,
          typesKey: typesBefore,
        },
      );
      final syncBefore = (await db.customSelect('''
        SELECT
          (SELECT COUNT(*) FROM sync_events) AS events,
          (SELECT COUNT(*) FROM sync_queue) AS queue_items
      ''').getSingle());

      await tester.pumpWidget(m03App(
        Scaffold(body: ExpensesPage(store: fixture.store)),
      ));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(ExpensesPage)));

      Future<void> addTypeInOpenManager(String typeName) async {
        await tester.tap(find.widgetWithText(TextButton, tr.text('add')));
        await tester.pumpAndSettle(const Duration(milliseconds: 100));
        await tester.enterText(
          find.byType(TextFormField).first,
          typeName,
        );
        await tester.tap(find.widgetWithText(FilledButton, tr.text('save')));
        await tester.pumpAndSettle(const Duration(milliseconds: 100));
        await tester.tap(find.widgetWithText(FilledButton, tr.text('done')));
        await tester.pumpAndSettle(const Duration(milliseconds: 100));
      }

      Future<void> openTypeManagerAndAdd(String typeName) async {
        await tester.tap(find.byIcon(Icons.add_card_outlined));
        await tester.pumpAndSettle(const Duration(milliseconds: 100));
        final categoryField = find.byType(DropdownButtonFormField<String>).first;
        await tester.tap(categoryField);
        await tester.pumpAndSettle(const Duration(milliseconds: 100));
        await tester.tap(find.text('Office').last);
        await tester.pumpAndSettle(const Duration(milliseconds: 100));
        await tester.tap(find.byTooltip(tr.text('manage_expense_types')));
        await tester.pumpAndSettle(const Duration(milliseconds: 100));
        await addTypeInOpenManager(typeName);
      }

      await db.customStatement("""
        CREATE TEMP TRIGGER r17_exp017_catalog_fault
        BEFORE INSERT ON settings
        WHEN NEW.key = '$typesKey'
        BEGIN SELECT RAISE(ABORT, 'R17 expense type second write fault'); END
      """);
      await openTypeManagerAndAdd('Audit type');

      Future<String?> durableValue(String key) async => (await db.customSelect(
            'SELECT value FROM settings WHERE key = ?',
            variables: <Variable<Object>>[Variable<String>(key)],
          ).getSingleOrNull())
              ?.read<String>('value');

      expect(await durableValue(categoriesKey), categoriesBefore);
      expect(await durableValue(typesKey), typesBefore);
      expect(LocalDatabaseService.getString(categoriesKey), categoriesBefore);
      expect(LocalDatabaseService.getString(typesKey), typesBefore);
      expect(find.textContaining('Expense catalog save failed'), findsOneWidget);
      await tester.tap(find.byType(DropdownButtonFormField<String>).last);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.text('Rent'), findsOneWidget);
      expect(find.text('Audit type'), findsNothing);
      await tester.pressKey(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(
        (await db.customSelect('''
          SELECT
            (SELECT COUNT(*) FROM sync_events) AS events,
            (SELECT COUNT(*) FROM sync_queue) AS queue_items
        ''').getSingle()).data,
        syncBefore.data,
      );

      await db.customStatement('DROP TRIGGER r17_exp017_catalog_fault');
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await addTypeInOpenManager('Audit type');

      expect(await durableValue(categoriesKey), isNot(categoriesBefore));
      final savedTypes = jsonDecode((await durableValue(typesKey))!)
          as Map<String, dynamic>;
      final officeTypes = (savedTypes['Office'] as List<dynamic>)
          .cast<Map<String, dynamic>>();
      expect(officeTypes.map((item) => item['en']), contains('Audit type'));
      await tester.tap(find.byType(DropdownButtonFormField<String>).last);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.text('Audit type'), findsOneWidget);
      expect(
        (await db.customSelect('''
          SELECT
            (SELECT COUNT(*) FROM sync_events) AS events,
            (SELECT COUNT(*) FROM sync_queue) AS queue_items
        ''').getSingle()).data,
        syncBefore.data,
      );
    },
  );
}
