import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/features/database/database_page.dart';
import 'package:ventio/models/sensitive_action.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

Future<void> _editRawValue(
  WidgetTester tester,
  AppLocalizations tr,
  String json,
) async {
  await tester.tap(find.byType(PopupMenuButton<String>).first);
  await tester.pumpAndSettle();
  await tester.tap(find.text(tr.text('edit_raw_json')));
  await tester.pumpAndSettle();
  final editor = find.descendant(
    of: find.byType(AlertDialog),
    matching: find.byType(TextField),
  );
  await tester.enterText(editor, json);
  await tester.tap(find.widgetWithText(FilledButton, tr.text('save_raw')));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('SYS-038 raw JSON write can restore the prior value with audit',
      (tester) async {
    m03UseWideView(tester);
    final directory = Directory.systemTemp.createTempSync(
      'm03-w2-raw-reversal-restart-',
    );
    final databaseFile = File('${directory.path}/database.sqlite');
    var fixture = (await tester.runAsync(
      () => M03Fixture.open(file: databaseFile),
    ))!;
    addTearDown(() async {
      await fixture.close();
      directory.deleteSync(recursive: true);
    });
    const key = 'm03_w2_raw_reversal_v1';
    const before = '{"phase":"before"}';
    const changed = '{"phase":"changed"}';
    await LocalDatabaseService.setString(key, before);

    await tester.pumpWidget(
      m03App(Scaffold(body: DatabasePage(store: fixture.store))),
    );
    await tester.pumpAndSettle();
    final tr = AppLocalizations.of(tester.element(find.byType(DatabasePage)));
    final unlockDialog = find.byType(AlertDialog);
    await tester.enterText(
      find.descendant(of: unlockDialog, matching: find.byType(TextField)),
      M03Fixture.ownerPassword,
    );
    final unlockRoute = ModalRoute.of(tester.element(unlockDialog))!;
    await tester.runAsync(() async {
      await tester.tap(find.widgetWithText(FilledButton, tr.text('unlock')));
      final timer = Stopwatch()..start();
      while (unlockRoute.isCurrent && timer.elapsed < const Duration(seconds: 10)) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(unlockRoute.isCurrent, isFalse);
    });
    await tester.pumpAndSettle();
    expect(
      await tester.runAsync(
        () => fixture.store.security.authorizeSensitiveAction(
          action: SensitiveAction.databaseDestructive,
          password: M03Fixture.ownerPassword,
        ),
      ),
      isTrue,
    );

    final tableSearch = find.byWidgetPredicate(
      (widget) => widget is TextField &&
          widget.decoration?.hintText == tr.text('search_tables'),
    );
    await tester.enterText(tableSearch, key);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, key));
    await tester.pumpAndSettle();

    await _editRawValue(tester, tr, changed);
    expect(await LocalDatabaseService.getString(key), changed);
    await _editRawValue(tester, tr, before);
    expect(await LocalDatabaseService.getString(key), before);

    final auditRows = await fixture.database.customSelect(
      'SELECT COUNT(*) AS count FROM audit_logs '
      'WHERE entity_type = ? AND entity_id = ? AND action = ?',
      variables: const <Variable<Object>>[
        Variable.withString('database'),
        Variable.withString(key),
        Variable.withString('raw_write'),
      ],
    ).getSingle();
    expect(auditRows.read<int>('count'), 2);
    expect(jsonDecode(await LocalDatabaseService.getString(key) ?? ''),
        <String, String>{'phase': 'before'});
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await tester.runAsync(fixture.close);
    fixture = (await tester.runAsync(
      () => M03Fixture.open(file: databaseFile),
    ))!;
    expect(jsonDecode(await LocalDatabaseService.getString(key) ?? ''),
        <String, String>{'phase': 'before'});
    final reopenedAuditRows = await fixture.database.customSelect(
      'SELECT COUNT(*) AS count FROM audit_logs '
      'WHERE entity_type = ? AND entity_id = ? AND action = ?',
      variables: const <Variable<Object>>[
        Variable.withString('database'),
        Variable.withString(key),
        Variable.withString('raw_write'),
      ],
    ).getSingle();
    expect(reopenedAuditRows.read<int>('count'), 2);
  });
}
