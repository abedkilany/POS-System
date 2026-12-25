import 'package:drift/drift.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/features/database/database_page.dart';
import 'package:ventio/models/sensitive_action.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

Future<void> _unlockDatabase(WidgetTester tester, AppLocalizations tr) async {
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

Future<void> _openSqlEditor(WidgetTester tester, AppLocalizations tr) async {
  await tester.tap(find.byType(PopupMenuButton<String>).first);
  await tester.pumpAndSettle();
  await tester.tap(
    find.widgetWithText(PopupMenuItem<String>, tr.text('sql_editor')),
  );
  await tester.pumpAndSettle();
}

Future<void> _executeConfirmedWrite(
  WidgetTester tester,
  AppLocalizations tr,
) async {
  await tester.tap(find.widgetWithText(FilledButton, tr.text('execute_sql')));
  await tester.pumpAndSettle();
  await tester.tap(find.widgetWithText(FilledButton, tr.text('execute')));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'M03 replayed idempotent SQL keeps one row and records both attempts',
    (tester) async {
      m03UseWideView(tester);
      final fixture = await m03OpenWidgetFixture(tester);
      await tester.pumpWidget(
        m03App(Scaffold(body: DatabasePage(store: fixture.store))),
      );
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(tester.element(find.byType(DatabasePage)));
      await _unlockDatabase(tester, tr);
      expect(
        await tester.runAsync(() => fixture.store.security
            .authorizeSensitiveAction(
              action: SensitiveAction.databaseDestructive,
              password: M03Fixture.ownerPassword,
            )),
        isTrue,
      );
      await _openSqlEditor(tester, tr);
      await tester.tap(find.widgetWithText(FilterChip, tr.text('write_mode')));
      await tester.pumpAndSettle();

      const key = 'm03-sys036-replayed-idempotent-sql';
      const sql =
          "INSERT OR IGNORE INTO local_key_values (key, value) "
          "VALUES ('$key', 'same SQL intent')";
      await tester.enterText(
        find.widgetWithText(TextField, tr.text('sql_editor')),
        sql,
      );
      final auditBefore = await fixture.database.customSelect(
        "SELECT COUNT(*) AS row_count FROM audit_logs "
        "WHERE entity_type = 'database' AND action = 'sql_write'",
      ).getSingle();
      await _executeConfirmedWrite(tester, tr);
      await _executeConfirmedWrite(tester, tr);

      final stored = await fixture.database.customSelect(
        'SELECT value FROM local_key_values WHERE key = ?',
        variables: const <Variable<Object>>[Variable<String>(key)],
      ).get();
      expect(stored, hasLength(1));
      expect(stored.single.read<String>('value'), 'same SQL intent');
      final auditAfter = await fixture.database.customSelect(
        "SELECT COUNT(*) AS row_count FROM audit_logs "
        "WHERE entity_type = 'database' AND action = 'sql_write'",
      ).getSingle();
      expect(
        auditAfter.read<int>('row_count'),
        auditBefore.read<int>('row_count') + 2,
      );
    },
  );
}
