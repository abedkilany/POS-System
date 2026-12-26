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
                key: const ValueKey<String>('m03-row-delete-left'),
                store: fixture.store,
              ),
            )),
          ),
          Expanded(
            child: m03App(Scaffold(
              body: DatabasePage(
                key: const ValueKey<String>('m03-row-delete-right'),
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

Future<void> _searchForKey(
  WidgetTester tester,
  Finder page,
  AppLocalizations tr,
  String key,
) async {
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
}

Future<void> _openDeleteSelectedRows(
  WidgetTester tester,
  Finder page,
  AppLocalizations tr,
) async {
  await tester.tap(
    find.descendant(of: page, matching: find.byType(PopupMenuButton<String>))
        .first,
  );
  await tester.pumpAndSettle();
  final deleteSelected = find.byWidgetPredicate(
    (widget) =>
        widget is PopupMenuItem<String> && widget.value == 'deleteSelected',
  );
  expect(deleteSelected, findsOneWidget);
  await tester.tap(deleteSelected);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'M03 concurrent selected-row deletes preserve both requested removals',
    (tester) async {
      m03UseWideView(tester);
      final fixture = await m03OpenWidgetFixture(tester);
      addTearDown(fixture.close);
      const key = 'm03-sys012-row-delete-concurrency';
      const before = <Map<String, String>>[
        <String, String>{'id': 'remove-first', 'label': 'first target'},
        <String, String>{'id': 'remove-second', 'label': 'second target'},
        <String, String>{'id': 'preserve', 'label': 'unselected row'},
      ];
      await LocalDatabaseService.setString(key, jsonEncode(before));

      await tester.pumpWidget(_twoDatabasePages(fixture));
      await tester.pumpAndSettle();
      final left = find.byKey(const ValueKey<String>('m03-row-delete-left'));
      final right = find.byKey(const ValueKey<String>('m03-row-delete-right'));
      final tr = AppLocalizations.of(tester.element(left));
      await _unlockDatabase(tester, left, tr);
      await _unlockDatabase(tester, right, tr);

      final authorized = await tester.runAsync(() => fixture.store.security
          .authorizeSensitiveAction(
            action: SensitiveAction.databaseDestructive,
            password: M03Fixture.ownerPassword,
          ));
      expect(authorized, isTrue);

      await _searchForKey(tester, left, tr, key);
      await _searchForKey(tester, right, tr, key);
      final leftChecks = find.descendant(of: left, matching: find.byType(Checkbox));
      final rightChecks = find.descendant(of: right, matching: find.byType(Checkbox));
      expect(leftChecks, findsNWidgets(4));
      expect(rightChecks, findsNWidgets(4));
      await tester.tap(leftChecks.at(1));
      await tester.pumpAndSettle();
      await tester.tap(rightChecks.at(2));
      await tester.pumpAndSettle();

      await _openDeleteSelectedRows(tester, left, tr);
      await _openDeleteSelectedRows(tester, right, tr);
      final confirmations = tester
          .widgetList<FilledButton>(
            find.widgetWithText(FilledButton, tr.text('delete')),
          )
          .toList(growable: false);
      expect(confirmations, hasLength(2));
      confirmations.first.onPressed!.call();
      confirmations.last.onPressed!.call();
      await tester.pumpAndSettle();

      final persisted = await fixture.database.customSelect(
        'SELECT value FROM local_key_values WHERE key = ?',
        variables: <Variable<Object>>[Variable<String>(key)],
      ).getSingle();
      final rows = jsonDecode(persisted.read<String>('value')) as List<dynamic>;
      expect(rows, hasLength(1));
      expect((rows.single as Map<String, dynamic>)['id'], 'preserve');
    },
  );
}
