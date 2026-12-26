import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/features/database/database_page.dart';
import 'package:ventio/models/sensitive_action.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

Widget _twoDatabasePages(M03Fixture fixture) => MaterialApp(
      home: Row(
        children: [
          Expanded(
            child: m03App(Scaffold(
              body: DatabasePage(
                key: const ValueKey<String>('m03-add-concurrency-left'),
                store: fixture.store,
              ),
            )),
          ),
          Expanded(
            child: m03App(Scaffold(
              body: DatabasePage(
                key: const ValueKey<String>('m03-add-concurrency-right'),
                store: fixture.store,
              ),
            )),
          ),
        ],
      ),
    );

Future<void> _unlockDatabase(
  WidgetTester tester,
  Finder page,
  AppLocalizations tr,
) async {
  final dialog = find.descendant(of: page, matching: find.byType(AlertDialog));
  await tester.enterText(
    find.descendant(of: dialog, matching: find.byType(TextField)),
    M03Fixture.ownerPassword,
  );
  final route = ModalRoute.of(tester.element(dialog))!;
  await tester.runAsync(() async {
    await tester.tap(find.widgetWithText(FilledButton, tr.text('unlock')).first);
    final timer = Stopwatch()..start();
    while (route.isCurrent && timer.elapsed < const Duration(seconds: 10)) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(route.isCurrent, isFalse);
  });
  await tester.pumpAndSettle();
}

Future<void> _openAddDialog(
  WidgetTester tester,
  Finder page,
  AppLocalizations tr,
) async {
  await tester.tap(
    find.descendant(of: page, matching: find.byType(PopupMenuButton<String>)).first,
  );
  await tester.pumpAndSettle();
  final add = find.byWidgetPredicate(
    (widget) => widget is PopupMenuItem<String> && widget.value == 'add',
  );
  expect(add, findsOneWidget);
  await tester.tap(add);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'M03 concurrent database Add Record operations preserve both rows',
    (tester) async {
      m03UseWideView(tester);
      final fixture = await m03OpenWidgetFixture(tester);
      addTearDown(fixture.close);
      const key = 'm03-sys037-add-row-concurrency';
      const initialValue = '[{"id":"base","label":"original row"}]';
      await LocalDatabaseService.setString(key, initialValue);

      await tester.pumpWidget(_twoDatabasePages(fixture));
      await tester.pumpAndSettle();
      final left = find.byKey(
        const ValueKey<String>('m03-add-concurrency-left'),
      );
      final right = find.byKey(
        const ValueKey<String>('m03-add-concurrency-right'),
      );
      final tr = AppLocalizations.of(tester.element(left));
      await _unlockDatabase(tester, left, tr);
      await _unlockDatabase(tester, right, tr);

      final authorized = await tester.runAsync(() => fixture.store.security
          .authorizeSensitiveAction(
            action: SensitiveAction.databaseDestructive,
            password: M03Fixture.ownerPassword,
          ));
      expect(authorized, isTrue);

      for (final page in <Finder>[left, right]) {
        final tableSearch = find.descendant(
          of: page,
          matching: find.byWidgetPredicate(
            (widget) => widget is TextField &&
                widget.decoration?.hintText == tr.text('search_tables'),
          ),
        );
        await tester.enterText(tableSearch, key);
        await tester.pumpAndSettle();
        await tester.tap(find.descendant(of: page, matching: find.text(key)));
        await tester.pumpAndSettle();
        await _openAddDialog(tester, page, tr);
      }

      final idFields = find.byWidgetPredicate(
        (widget) => widget is TextField && widget.decoration?.labelText == 'id',
      );
      final labelFields = find.byWidgetPredicate(
        (widget) =>
            widget is TextField && widget.decoration?.labelText == 'label',
      );
      expect(idFields, findsNWidgets(2));
      expect(labelFields, findsNWidgets(2));
      await tester.enterText(idFields.first, 'm03-concurrent-row-first');
      await tester.enterText(labelFields.first, 'first concurrent row');
      await tester.enterText(idFields.last, 'm03-concurrent-row-second');
      await tester.enterText(labelFields.last, 'second concurrent row');

      final addButtons = tester
          .widgetList<FilledButton>(
            find.widgetWithText(FilledButton, tr.text('add_record')),
          )
          .toList(growable: false);
      expect(addButtons, hasLength(2));
      addButtons.first.onPressed!.call();
      addButtons.last.onPressed!.call();
      await tester.pumpAndSettle();

      final persisted = await fixture.database.customSelect(
        'SELECT value FROM local_key_values WHERE key = ?',
        variables: <Variable<Object>>[Variable<String>(key)],
      ).getSingle();
      final rows = jsonDecode(persisted.read<String>('value')) as List<dynamic>;
      final rowIds = rows
          .whereType<Map<String, dynamic>>()
          .map((row) => row['id'])
          .toSet();
      expect(rowIds, containsAll(<String>{
        'base',
        'm03-concurrent-row-first',
        'm03-concurrent-row-second',
      }));
      expect(rows, hasLength(3));
    },
  );
}
