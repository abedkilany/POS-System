import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/features/database/database_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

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
      'M03 database-view actor cannot invoke selected-row deletion',
      (tester) async {
    m03UseWideView(tester);
    final fixture = (await tester.runAsync(() => M03Fixture.open()))!;
    const key = 'm03_w2_database_delete_rows_v1';
    const expected = <Map<String, Object>>[
      {'id': 1, 'label': 'M03 keep'},
      {'id': 2, 'label': 'M03 protected'},
    ];
    await LocalDatabaseService.setString(key, jsonEncode(expected));

    await tester.pumpWidget(_databaseApp(fixture));
    await tester.pumpAndSettle();
    var tr = AppLocalizations.of(tester.element(find.byType(DatabasePage)));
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
    expect(find.text('M03 protected'), findsOneWidget);

    await fixture.store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'm03-w2-database-reader',
        fullName: 'M03 database reader',
        username: 'm03-w2-database-reader',
        passwordHash: '',
        roleId: 'm03-w2-database-reader',
      ),
      currentRole: 'm03-w2-database-reader',
      permissions: const <String>{AppPermission.databaseView},
      rememberLogin: false,
    );
    await tester.pumpWidget(_databaseApp(fixture));
    await tester.pumpAndSettle();
    tr = AppLocalizations.of(tester.element(find.byType(DatabasePage)));
    expect(fixture.store.security.hasPermission(AppPermission.databaseView),
        isTrue);
    expect(fixture.store.security.canManageDatabase, isFalse);

    // DataTable renders its select-all checkbox first, then one checkbox per row.
    await tester.tap(find.byType(Checkbox).at(1));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(PopupMenuButton<String>).first);
    await tester.pumpAndSettle();
    final deleteSelected = find.byWidgetPredicate(
      (widget) => widget is PopupMenuItem<String> &&
          widget.value == 'deleteSelected',
    );
    expect(deleteSelected, findsOneWidget);
    expect(tester.widget<PopupMenuItem<String>>(deleteSelected).enabled,
        isFalse);
    expect(find.byType(AlertDialog), findsNothing);

    final stored = await fixture.database.customSelect(
      'SELECT value FROM settings WHERE key = ?',
      variables: const <Variable<Object>>[
        Variable.withString(key),
      ],
    ).getSingle();
    expect(jsonDecode(stored.read<String>('value')), expected);
  });
}
