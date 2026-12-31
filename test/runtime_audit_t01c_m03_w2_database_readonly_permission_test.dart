import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/features/database/database_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/sensitive_action.dart';
import 'package:ventio/models/user_role.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

Widget _databaseApp(M03Fixture fixture) =>
    m03App(Scaffold(body: DatabasePage(store: fixture.store)));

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
  expect(dialog, findsNothing);
}

Future<void> _enterSqlEditor(WidgetTester tester, AppLocalizations tr) async {
  await tester.tap(find.byType(PopupMenuButton<String>).first);
  await tester.pumpAndSettle();
  await tester.tap(
    find.widgetWithText(PopupMenuItem<String>, tr.text('sql_editor')),
  );
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'database viewer can query rows but cannot execute a SQL write',
    (tester) async {
      m03UseWideView(tester);
      final fixture = await m03OpenWidgetFixture(tester);
      await fixture.database.customStatement(
        'CREATE TABLE m03_readonly_permission_fixture '
        '(id INTEGER PRIMARY KEY, label TEXT NOT NULL)',
      );
      await fixture.database.customStatement(
        "INSERT INTO m03_readonly_permission_fixture VALUES "
        "(1, 'M03 private oak'), (2, 'M03 visible cedar')",
      );

      await tester.pumpWidget(_databaseApp(fixture));
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(
        tester.element(find.byType(DatabasePage)),
      );
      await _unlockDatabase(tester, tr);

      expect(
        await tester.runAsync(
          () => fixture.store.security.authorizeSensitiveAction(
            action: SensitiveAction.rolesManage,
            password: M03Fixture.ownerPassword,
          ),
        ),
        isTrue,
      );
      await fixture.store.security.addOrUpdateRole(const UserRole(
        id: 'm03-database-viewer',
        name: 'M03 database viewer',
        permissions: {AppPermission.databaseView},
      ));
      await fixture.store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm03-database-viewer-user',
          fullName: 'M03 database viewer',
          username: 'm03-database-viewer',
          passwordHash: '',
          roleId: 'm03-database-viewer',
        ),
        currentRole: 'm03-database-viewer',
        permissions: const {AppPermission.databaseView},
        rememberLogin: false,
      );
      await tester.pumpWidget(_databaseApp(fixture));
      await tester.pumpAndSettle();

      expect(
        fixture.store.security.hasPermission(AppPermission.databaseView),
        isTrue,
      );
      expect(fixture.store.security.canManageDatabase, isFalse);
      await _enterSqlEditor(tester, tr);
      final writeMode = find.widgetWithText(FilterChip, tr.text('write_mode'));
      expect(tester.widget<FilterChip>(writeMode).onSelected, isNull);

      await tester.enterText(
        find.widgetWithText(TextField, tr.text('sql_editor')),
        'SELECT id, label FROM m03_readonly_permission_fixture WHERE id = 2',
      );
      await tester.tap(
        find.widgetWithText(FilledButton, tr.text('run_query')),
      );
      await tester.pumpAndSettle();

      expect(find.text('M03 visible cedar'), findsOneWidget);
      expect(find.text('M03 private oak'), findsNothing);
      expect(find.text('1 row(s)'), findsOneWidget);

      await tester.enterText(
        find.widgetWithText(TextField, tr.text('sql_editor')),
        "UPDATE m03_readonly_permission_fixture "
        "SET label = 'M03 unauthorized write' WHERE id = 2",
      );
      await tester.tap(
        find.widgetWithText(FilledButton, tr.text('run_query')),
      );
      await tester.pumpAndSettle();
      expect(
        find.textContaining(tr.text('sql_script_contains_writes')),
        findsOneWidget,
      );

      final rows = await fixture.database.customSelect(
        'SELECT id, label FROM m03_readonly_permission_fixture ORDER BY id',
      ).get();
      expect(rows.map((row) => row.data), [
        {'id': 1, 'label': 'M03 private oak'},
        {'id': 2, 'label': 'M03 visible cedar'},
      ]);
    },
  );
}
