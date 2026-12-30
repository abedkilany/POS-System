import 'dart:io';

import 'package:drift/drift.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/features/expenses/expenses_page.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  testWidgets(
    'EXP-001 mounted expense form retries its persisted create intent after draft edits',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final directory = (await tester.runAsync(
        () => Directory.systemTemp.createTemp('r18-exp001-'),
      ))!;
      final file = File('${directory.path}/expense.sqlite');
      final secureValues = <String, String>{};
      Future<M03Fixture> open({bool preserve = false}) => M03Fixture.open(
        file: file,
        secureStorageValues: secureValues,
        preserveExistingIdentity: preserve,
      );
      var fixture = (await tester.runAsync(open))!;
      addTearDown(() async {
        await fixture.close();
        if (await directory.exists()) await directory.delete(recursive: true);
      });
      final store = fixture.store;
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
      final tr = AppLocalizations.of(tester.element(find.byType(ExpensesPage)));

      await tester.tap(find.widgetWithText(
        FilledButton,
        tr.text('add_expense'),
      ));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.byType(DropdownButtonFormField<String>).at(0));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.text('Office').last);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.byType(DropdownButtonFormField<String>).at(1));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.text('Rent').last);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.enterText(find.byType(TextFormField).at(0), '125');
      await tester.enterText(find.byType(TextFormField).at(1), 'Initial note');
      await fixture.database.customStatement("""
        CREATE TRIGGER abort_exp001_create
        BEFORE INSERT ON expenses WHEN NEW.title = 'Rent'
        BEGIN SELECT RAISE(ABORT, 'fixture expense draft write failure'); END
      """);
      await tester.tap(find.widgetWithText(FilledButton, tr.text('save')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.textContaining('fixture expense draft write failure'), findsOneWidget);
      expect(store.commerce.expenses, isEmpty);
      final aborted = await fixture.database.customSelect(
        "SELECT id FROM expenses WHERE title = 'Rent' AND deleted_at = ''",
      ).get();
      expect(aborted, isEmpty);
      await fixture.database.customStatement('DROP TRIGGER abort_exp001_create');
      await tester.tap(find.widgetWithText(SnackBarAction, 'Retry'));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      final original = store.commerce.expenses.single;
      expect(original.title, 'Rent');
      expect(original.category, 'Office');
      expect(original.notes, 'Initial note');

      await tester.tap(find.byType(PopupMenuButton<String>).first);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.text(tr.text('edit_expense')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.enterText(find.byType(TextFormField).at(1), 'Edited note');
      await tester.tap(find.widgetWithText(FilledButton, tr.text('save')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      expect(
        store.commerce.expenses.singleWhere((item) => item.id == original.id).notes,
        'Edited note',
      );
      final db = fixture.database;
      final beforeReplay = await db.customSelect(
        'SELECT COUNT(*) AS c FROM audit_logs WHERE entity_type = ? AND entity_id = ?',
        variables: <Variable<Object>>[
          const Variable<String>('expense'),
          Variable<String>(original.id),
        ],
      ).getSingle();
      final beforeCount = beforeReplay.read<int>('c');

      final eventRows = await db.customSelect(
        "SELECT id FROM sync_events WHERE entity_type = 'expense' AND entity_id = ? ORDER BY id",
        variables: [Variable<String>(original.id)],
      ).get();
      expect(eventRows, isNotEmpty);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(fixture.close);
      fixture = (await tester.runAsync(() => open(preserve: true)))!;
      await tester.runAsync(() => fixture.store.commerce.addOrUpdateExpense(
        original,
        requestId: original.id,
      ));

      final durable = await fixture.database.customSelect(
        'SELECT COUNT(*) AS c, MAX(notes) AS notes FROM expenses WHERE id = ? AND deleted_at = ?',
        variables: <Variable<Object>>[
          Variable<String>(original.id),
          const Variable<String>(''),
        ],
      ).getSingle();
      final afterReplay = await fixture.database.customSelect(
        'SELECT COUNT(*) AS c FROM audit_logs WHERE entity_type = ? AND entity_id = ?',
        variables: <Variable<Object>>[
          const Variable<String>('expense'),
          Variable<String>(original.id),
        ],
      ).getSingle();
      expect(durable.read<int>('c'), 1);
      expect(durable.read<String>('notes'), 'Edited note');
      expect(afterReplay.read<int>('c'), beforeCount);
      final reopenedEvents = await fixture.database.customSelect(
        "SELECT id FROM sync_events WHERE entity_type = 'expense' AND entity_id = ? ORDER BY id",
        variables: [Variable<String>(original.id)],
      ).get();
      expect(reopenedEvents.map((row) => row.data), eventRows.map((row) => row.data));
      expect(
        fixture.store.commerce.expenses.singleWhere((item) => item.id == original.id).notes,
        'Edited note',
      );
    },
  );

  test(
    'EXP-001 durable replay is SQLite-scoped and does not claim fallback support',
    () {
      final source = File(
        'lib/data/app_store_catalog_parties_expenses_expense_posting.dart',
      ).readAsStringSync();
      expect(source, contains("_createIntentKey('expense_draft', requestId)"));
      expect(source, contains('_saveCreateIntent('));
      expect(source, contains('Durable expense draft replay requires SQLite.'));
    },
  );
}
