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

void main() {
  testWidgets(
    'M03 database-view actor can browse a selected persisted table row',
    (tester) async {
      m03UseWideView(tester);
      final fixture = await m03OpenWidgetFixture(tester);
      const tableKey = 'm03-sys034-browse-table';
      const rowValue = 'M03 visible database row';
      final storedJson = jsonEncode(<Map<String, Object>>[
        <String, Object>{'id': 17, 'label': rowValue},
      ]);
      await LocalDatabaseService.setString(tableKey, storedJson);

      await tester.pumpWidget(_databaseApp(fixture));
      await tester.pumpAndSettle();
      var tr = AppLocalizations.of(tester.element(find.byType(DatabasePage)));
      await _unlockDatabase(tester, tr);

      await fixture.store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm03-database-browse-only',
          fullName: 'M03 database viewer',
          username: 'm03-database-browse-only',
          passwordHash: '',
          roleId: 'm03-database-browse-only',
        ),
        currentRole: 'm03-database-browse-only',
        permissions: const <String>{AppPermission.databaseView},
        rememberLogin: false,
      );
      await tester.pumpWidget(_databaseApp(fixture));
      await tester.pumpAndSettle();

      tr = AppLocalizations.of(tester.element(find.byType(DatabasePage)));
      expect(fixture.store.security.hasPermission(AppPermission.databaseView), isTrue);
      expect(fixture.store.security.canManageDatabase, isFalse);
      await tester.tap(find.text(tableKey));
      await tester.pumpAndSettle();

      expect(find.text(rowValue), findsOneWidget);
      final persisted = await fixture.database.customSelect(
        'SELECT value FROM local_key_values WHERE key = ?',
        variables: <Variable<Object>>[Variable<String>(tableKey)],
      ).getSingle();
      expect(persisted.read<String>('value'), storedJson);
      expect(find.text(tr.text('no_access_database_tools')), findsNothing);
    },
  );
}
