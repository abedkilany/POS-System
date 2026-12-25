import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/app_logging_service.dart';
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
  testWidgets(
      'M03 selected-row deletion persists before its audit write fails',
      (tester) async {
    m03UseWideView(tester);
    final fixture = (await tester.runAsync(() => M03Fixture.open()))!;
    const key = 'm03_w2_database_delete_failure_rows_v1';
    const before = <Map<String, Object>>[
      {'id': 1, 'label': 'M03 keep'},
      {'id': 2, 'label': 'M03 selected'},
    ];
    const after = <Map<String, Object>>[
      {'id': 1, 'label': 'M03 keep'},
    ];
    await LocalDatabaseService.setString(key, jsonEncode(before));
    await fixture.database.customStatement('''
      CREATE TRIGGER m03_abort_database_delete_audit
      BEFORE INSERT ON audit_logs
      WHEN NEW.action = 'raw_write' AND NEW.entity_id = '$key'
      BEGIN
        SELECT RAISE(ABORT, 'injected selected-row audit failure');
      END
    ''');
    addTearDown(() async {
      await fixture.database.customStatement(
        'DROP TRIGGER IF EXISTS m03_abort_database_delete_audit',
      );
      await AuditLogger.flushPending();
    });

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
    expect(find.text('M03 keep'), findsOneWidget);
    expect(find.text('M03 selected'), findsOneWidget);

    await tester.tap(find.byType(Checkbox).at(1));
    await tester.pumpAndSettle();
    expect(fixture.store.security.canManageDatabase, isTrue);
    final deleteMenu = tester.widget<PopupMenuButton<String>>(
      find.byType(PopupMenuButton<String>).first,
    );

    Object? callbackError;
    runZonedGuarded<void>(
      () => deleteMenu.onSelected!.call('deleteSelected'),
      (error, _) => callbackError = error,
    );
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, tr.text('delete')));
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump();
    expect(
      callbackError,
      isA<Object>().having(
        (error) => error.toString(),
        'injected audit failure',
        contains('injected selected-row audit failure'),
      ),
    );

    final stored = await fixture.database.customSelect(
      'SELECT value FROM settings WHERE key = ?',
      variables: const <Variable<Object>>[
        Variable.withString(key),
      ],
    ).getSingle();
    expect(jsonDecode(stored.read<String>('value')), after);
    // The database write succeeded, but the later audit failure prevented
    // _reload from refreshing the DatabasePage's in-memory preimage.
    expect(find.text('M03 keep'), findsOneWidget);
    expect(find.text('M03 selected'), findsOneWidget);
    final auditRows = await fixture.database.customSelect(
      "SELECT action FROM audit_logs WHERE action = 'raw_write' "
      'AND entity_id = ?',
      variables: const <Variable<Object>>[
        Variable.withString(key),
      ],
    ).get();
    expect(auditRows, isEmpty);
    await fixture.database.customStatement(
      'DROP TRIGGER IF EXISTS m03_abort_database_delete_audit',
    );
    // The failed audit insert stays queued for the logger's next flush. Drain it
    // after observing the split above so this fixture leaves no pending record.
    await AuditLogger.flushPending();
    final retriedAuditRows = await fixture.database.customSelect(
      "SELECT action FROM audit_logs WHERE action = 'raw_write' "
      'AND entity_id = ?',
      variables: const <Variable<Object>>[
        Variable.withString(key),
      ],
    ).get();
    expect(retriedAuditRows, hasLength(1));
  });
}
