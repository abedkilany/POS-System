import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/features/database/database_page.dart';
import 'package:ventio/models/sensitive_action.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

Widget _databaseApp(M03Fixture fixture) =>
    m03App(Scaffold(body: DatabasePage(store: fixture.store)));

Future<AppLocalizations> _openDatabasePage(
  WidgetTester tester,
  M03Fixture fixture,
) async {
  await tester.pumpWidget(_databaseApp(fixture));
  await tester.pumpAndSettle();
  final tr = AppLocalizations.of(tester.element(find.byType(DatabasePage)));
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
  expect(
    await tester.runAsync(() => fixture.store.security.authorizeSensitiveAction(
          action: SensitiveAction.databaseDestructive,
          password: M03Fixture.ownerPassword,
        )),
    isTrue,
  );
  return tr;
}

Future<void> _confirmKeyDelete(
  WidgetTester tester,
  AppLocalizations tr,
  String key,
) async {
  await tester.tap(find.byTooltip(tr.text('delete_selected_table_key')));
  await tester.pumpAndSettle();
  await tester.tap(find.widgetWithText(FilledButton, tr.text('delete_key')));
  await tester.pumpAndSettle();
  expect(find.text(key), findsNothing);
}

void main() {
  testWidgets(
    'SYS-039 selected key and audit roll back together on audit failure',
    (tester) async {
      m03UseWideView(tester);
      final fixture = await m03OpenWidgetFixture(tester);
      const key = 'r10-sys039-audit-failure-key';
      const value = 'delete-atomically';
      await LocalDatabaseService.setString(key, value);
      await fixture.database.customStatement('''
        CREATE TRIGGER r10_fail_sys039_delete_audit
        BEFORE INSERT ON audit_logs
        WHEN NEW.entity_type = 'database'
          AND NEW.entity_id = '$key'
          AND NEW.action = 'delete_key'
        BEGIN
          SELECT RAISE(ABORT, 'R10 injected database deletion audit failure');
        END;
      ''');
      addTearDown(() => fixture.database.customStatement(
            'DROP TRIGGER IF EXISTS r10_fail_sys039_delete_audit',
          ));

      final tr = await _openDatabasePage(tester, fixture);
      await tester.tap(find.text(key));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(tr.text('delete_selected_table_key')));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, tr.text('delete_key')));
      await tester.pumpAndSettle();

      expect(
        tester.takeException().toString(),
        contains('R10 injected database deletion audit failure'),
      );
      final persistedAfterFailure = await fixture.database.customSelect(
        'SELECT value FROM local_key_values WHERE key = ?',
        variables: <Variable<Object>>[Variable<String>(key)],
      ).getSingle();
      expect(persistedAfterFailure.read<String>('value'), value);
      expect(find.text(key), findsOneWidget);
      final failedAudit = await fixture.database.customSelect(
        """SELECT COUNT(*) AS row_count FROM audit_logs
           WHERE entity_type = 'database' AND entity_id = ?
             AND action = 'delete_key'""",
        variables: <Variable<Object>>[Variable<String>(key)],
      ).getSingle();
      expect(failedAudit.read<int>('row_count'), 0);

      await fixture.database.customStatement(
        'DROP TRIGGER IF EXISTS r10_fail_sys039_delete_audit',
      );
      await _confirmKeyDelete(tester, tr, key);
      final afterDelete = await fixture.database.customSelect(
        'SELECT key FROM local_key_values WHERE key = ?',
        variables: <Variable<Object>>[Variable<String>(key)],
      ).get();
      expect(afterDelete, isEmpty);
      final committedAudit = await fixture.database.customSelect(
        """SELECT COUNT(*) AS row_count FROM audit_logs
           WHERE entity_type = 'database' AND entity_id = ?
             AND action = 'delete_key'""",
        variables: <Variable<Object>>[Variable<String>(key)],
      ).getSingle();
      expect(committedAudit.read<int>('row_count'), 1);
    },
  );

  testWidgets(
    'SYS-012 selected row and audit roll back together on audit failure',
    (tester) async {
      m03UseWideView(tester);
      final fixture = await m03OpenWidgetFixture(tester);
      const key = 'r10-sys012-selected-rows-v1';
      const before = <Map<String, Object>>[
        {'id': 1, 'label': 'Keep row'},
        {'id': 2, 'label': 'Selected row'},
      ];
      await LocalDatabaseService.setString(key, jsonEncode(before));
      await fixture.database.customStatement('''
        CREATE TRIGGER r10_fail_sys012_row_audit
        BEFORE INSERT ON audit_logs
        WHEN NEW.entity_type = 'database'
          AND NEW.entity_id = '$key'
          AND NEW.action = 'raw_write'
        BEGIN
          SELECT RAISE(ABORT, 'R10 injected selected-row audit failure');
        END;
      ''');
      addTearDown(() => fixture.database.customStatement(
            'DROP TRIGGER IF EXISTS r10_fail_sys012_row_audit',
          ));

      final tr = await _openDatabasePage(tester, fixture);
      final tableSearch = find.byWidgetPredicate(
        (widget) => widget is TextField &&
            widget.decoration?.hintText == tr.text('search_tables'),
      );
      await tester.enterText(tableSearch, key);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ListTile, key));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(Checkbox).at(1));
      await tester.pumpAndSettle();
      final deleteMenu = tester.widget<PopupMenuButton<String>>(
        find.byType(PopupMenuButton<String>).first,
      );
      await tester.runAsync(() async {
        deleteMenu.onSelected!.call('deleteSelected');
      });
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, tr.text('delete')));
      await tester.pumpAndSettle();

      expect(
        tester.takeException().toString(),
        contains('R10 injected selected-row audit failure'),
      );
      final persistedAfterFailure = await fixture.database.customSelect(
        'SELECT value FROM settings WHERE key = ?',
        variables: <Variable<Object>>[Variable<String>(key)],
      ).getSingle();
      expect(jsonDecode(persistedAfterFailure.read<String>('value')), before);
      final mirrorAfterFailure = await fixture.database.customSelect(
        'SELECT value FROM local_key_values WHERE key = ?',
        variables: <Variable<Object>>[Variable<String>(key)],
      ).getSingle();
      expect(mirrorAfterFailure.read<String>('value'),
          persistedAfterFailure.read<String>('value'));
      expect(find.text('Selected row'), findsOneWidget);
      final failedAudit = await fixture.database.customSelect(
        """SELECT COUNT(*) AS row_count FROM audit_logs
           WHERE entity_type = 'database' AND entity_id = ?
             AND action = 'raw_write'""",
        variables: <Variable<Object>>[Variable<String>(key)],
      ).getSingle();
      expect(failedAudit.read<int>('row_count'), 0);

      await fixture.database.customStatement(
        'DROP TRIGGER IF EXISTS r10_fail_sys012_row_audit',
      );
      final retryMenu = tester.widget<PopupMenuButton<String>>(
        find.byType(PopupMenuButton<String>).first,
      );
      await tester.runAsync(() async {
        retryMenu.onSelected!.call('deleteSelected');
      });
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, tr.text('delete')));
      await tester.pumpAndSettle();

      final committedValue = await fixture.database.customSelect(
        'SELECT value FROM settings WHERE key = ?',
        variables: <Variable<Object>>[Variable<String>(key)],
      ).getSingle();
      expect(jsonDecode(committedValue.read<String>('value')), <Object>[before.first]);
      final committedMirror = await fixture.database.customSelect(
        'SELECT value FROM local_key_values WHERE key = ?',
        variables: <Variable<Object>>[Variable<String>(key)],
      ).getSingle();
      expect(committedMirror.read<String>('value'),
          committedValue.read<String>('value'));
      final committedAudit = await fixture.database.customSelect(
        """SELECT COUNT(*) AS row_count FROM audit_logs
           WHERE entity_type = 'database' AND entity_id = ?
             AND action = 'raw_write'""",
        variables: <Variable<Object>>[Variable<String>(key)],
      ).getSingle();
      expect(committedAudit.read<int>('row_count'), 1);
    },
  );
}
