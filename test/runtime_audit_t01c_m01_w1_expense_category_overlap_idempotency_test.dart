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
    'EXP-013.concurrency overlapping category editors persist one category',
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

      final addCategory = tester.widget<TextButton>(
        find.widgetWithText(TextButton, tr.text('add')),
      );
      addCategory.onPressed!();
      addCategory.onPressed!();
      await tester.pumpAndSettle();

      final englishName = find.byWidgetPredicate(
        (widget) =>
            widget is TextFormField &&
            widget.decoration?.labelText == tr.text('english_name'),
      );
      expect(englishName, findsNWidgets(2));
      await tester.enterText(englishName.last, 'M01 W1 Concurrent Category');
      await tester.tap(find.widgetWithText(FilledButton, tr.text('save')).last);
      await tester.pumpAndSettle();

      expect(englishName, findsOneWidget);
      await tester.enterText(englishName, 'M01 W1 Concurrent Category');
      await tester.tap(find.widgetWithText(FilledButton, tr.text('save')).last);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, tr.text('done')));
      await tester.pumpAndSettle();

      final persisted = await database.customSelect(
        'SELECT value FROM settings WHERE key = ?',
        variables: const <Variable<Object>>[
          Variable<String>('expense_categories_master_v1'),
        ],
      ).getSingle();
      final categories = jsonDecode(persisted.read<String>('value')) as List;
      final matchingCategories = categories
          .whereType<Map>()
          .where((item) => item['en'] == 'M01 W1 Concurrent Category')
          .toList(growable: false);

      expect(matchingCategories, hasLength(1));
      expect(tester.takeException(), isNull);
    },
  );
}
