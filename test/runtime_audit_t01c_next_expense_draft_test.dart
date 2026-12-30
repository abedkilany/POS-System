import 'dart:io';

import 'package:drift/drift.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/features/expenses/expenses_page.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'EXP-001 mounted expense form retries its persisted create intent after draft edits',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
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
      await tester.tap(find.widgetWithText(FilledButton, tr.text('save')));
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
      final db = SqliteMigrationManager.database!;
      final beforeReplay = await db.customSelect(
        'SELECT COUNT(*) AS c FROM audit_logs WHERE entity_type = ? AND entity_id = ?',
        variables: <Variable<Object>>[
          const Variable<String>('expense'),
          Variable<String>(original.id),
        ],
      ).getSingle();
      final beforeCount = beforeReplay.read<int>('c');

      // Rebuild the scalar cache over the same SQLite database before replay.
      await LocalDatabaseService.useSqliteDatabaseForTesting(db);
      await store.commerce.addOrUpdateExpense(
        original,
        requestId: original.id,
      );

      final durable = await db.customSelect(
        'SELECT COUNT(*) AS c, MAX(notes) AS notes FROM expenses WHERE id = ? AND deleted_at = ?',
        variables: <Variable<Object>>[
          Variable<String>(original.id),
          const Variable<String>(''),
        ],
      ).getSingle();
      final afterReplay = await db.customSelect(
        'SELECT COUNT(*) AS c FROM audit_logs WHERE entity_type = ? AND entity_id = ?',
        variables: <Variable<Object>>[
          const Variable<String>('expense'),
          Variable<String>(original.id),
        ],
      ).getSingle();
      expect(durable.read<int>('c'), 1);
      expect(durable.read<String>('notes'), 'Edited note');
      expect(afterReplay.read<int>('c'), beforeCount);
      expect(
        store.commerce.expenses.singleWhere((item) => item.id == original.id).notes,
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
