import 'package:drift/drift.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/features/database/database_page.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

Widget _databaseApp(M03Fixture fixture) =>
    m03App(Scaffold(body: DatabasePage(store: fixture.store)));

Future<void> _unlockAsOwner(WidgetTester tester, AppLocalizations tr) async {
  final dialog = find.byType(AlertDialog);
  await tester.enterText(
    find.descendant(of: dialog, matching: find.byType(TextField)),
    M03Fixture.ownerPassword,
  );
  final route = ModalRoute.of(tester.element(dialog))!;
  await tester.runAsync(() async {
    await tester.tap(find.widgetWithText(FilledButton, tr.text('unlock')));
    final timer = Stopwatch()..start();
    while (route.isCurrent && timer.elapsed < const Duration(seconds: 10)) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(route.isCurrent, isFalse);
  });
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('M03 raw JSON editor rejects malformed JSON without writing',
      (tester) async {
    m03UseWideView(tester);
    final fixture = (await tester.runAsync(() => M03Fixture.open()))!;
    addTearDown(fixture.close);
    const key = 'm03_w2_database_raw_invalid_v1';
    const value = '{"label":"preserved value"}';
    await LocalDatabaseService.setString(key, value);

    await tester.pumpWidget(_databaseApp(fixture));
    await tester.pumpAndSettle();
    final tr = AppLocalizations.of(tester.element(find.byType(DatabasePage)));
    await _unlockAsOwner(tester, tr);
    final tableSearch = find.byWidgetPredicate(
      (widget) => widget is TextField &&
          widget.decoration?.hintText == tr.text('search_tables'),
    );
    await tester.enterText(tableSearch, key);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, key));
    await tester.pumpAndSettle();

    await tester.tap(find.byType(PopupMenuButton<String>).first);
    await tester.pumpAndSettle();
    final rawEdit = find.byWidgetPredicate(
      (widget) => widget is PopupMenuItem<String> && widget.value == 'raw',
    );
    expect(tester.widget<PopupMenuItem<String>>(rawEdit).enabled, isTrue);
    await tester.tap(rawEdit);
    await tester.pumpAndSettle();

    final editor = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(TextField),
    );
    await tester.enterText(editor, '{"broken":');
    await tester.tap(find.widgetWithText(FilledButton, tr.text('save_raw')));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text(tr.text('invalid_json')), findsOneWidget);

    final stored = await fixture.database.customSelect(
      'SELECT value FROM settings WHERE key = ?',
      variables: const <Variable<Object>>[
        Variable.withString(key),
      ],
    ).getSingle();
    expect(stored.read<String>('value'), value);
    final rawWriteAudits = await fixture.database.customSelect(
      "SELECT id FROM audit_logs WHERE action = 'raw_write' "
      'AND entity_id = ?',
      variables: const <Variable<Object>>[
        Variable.withString(key),
      ],
    ).get();
    expect(rawWriteAudits, isEmpty);
  });
}
