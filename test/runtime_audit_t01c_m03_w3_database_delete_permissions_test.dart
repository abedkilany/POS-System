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
    'M03 database viewer cannot delete a selected persisted key',
    (tester) async {
      m03UseWideView(tester);
      final fixture = await m03OpenWidgetFixture(tester);
      const protectedKey = 'm03-sys039-protected-key';
      await LocalDatabaseService.setString(protectedKey, 'preserve-me');

      await tester.pumpWidget(_databaseApp(fixture));
      await tester.pumpAndSettle();
      var tr = AppLocalizations.of(
        tester.element(find.byType(DatabasePage)),
      );
      await _unlockDatabase(tester, tr);

      await fixture.store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm03-database-view-only',
          fullName: 'M03 database viewer',
          username: 'm03-database-view-only',
          passwordHash: '',
          roleId: 'm03-database-view-only',
        ),
        currentRole: 'm03-database-view-only',
        permissions: const <String>{AppPermission.databaseView},
        rememberLogin: false,
      );
      await tester.pumpWidget(_databaseApp(fixture));
      await tester.pumpAndSettle();

      tr = AppLocalizations.of(tester.element(find.byType(DatabasePage)));
      final keyEntry = find.text(protectedKey);
      expect(keyEntry, findsOneWidget);
      await tester.tap(keyEntry);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(tr.text('delete_selected_table_key')));
      await tester.pumpAndSettle();

      expect(find.text(tr.text('delete_database_key')), findsNothing);
      final persisted = await fixture.database.customSelect(
        'SELECT value FROM local_key_values WHERE key = ?',
        variables: <Variable<Object>>[
          Variable<String>(protectedKey),
        ],
      ).getSingle();
      expect(persisted.read<String>('value'), 'preserve-me');
      final deleteAuditRows = await fixture.database.customSelect(
        "SELECT COUNT(*) AS row_count FROM audit_logs "
        "WHERE entity_type = 'database' AND entity_id = ? "
        "AND action = 'delete_key'",
        variables: <Variable<Object>>[
          Variable<String>(protectedKey),
        ],
      ).getSingle();
      expect(deleteAuditRows.read<int>('row_count'), 0);
    },
  );
}
