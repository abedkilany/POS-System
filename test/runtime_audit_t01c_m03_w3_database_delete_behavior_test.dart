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
    'M03 cancelling selected database-key deletion preserves persisted data',
    (tester) async {
      m03UseWideView(tester);
      final fixture = await m03OpenWidgetFixture(tester);
      const key = 'm03-sys039-cancelled-key';
      await LocalDatabaseService.setString(key, 'retain-this-value');

      await tester.pumpWidget(_databaseApp(fixture));
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(
        tester.element(find.byType(DatabasePage)),
      );
      await _unlockDatabase(tester, tr);
      expect(
        await tester.runAsync(() => fixture.store.security
            .authorizeSensitiveAction(
              action: SensitiveAction.databaseDestructive,
              password: M03Fixture.ownerPassword,
            )),
        isTrue,
      );

      await tester.tap(find.text(key));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(tr.text('delete_selected_table_key')));
      await tester.pumpAndSettle();
      expect(find.text(tr.text('delete_database_key')), findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, tr.text('cancel')));
      await tester.pumpAndSettle();

      final persisted = await fixture.database.customSelect(
        'SELECT value FROM local_key_values WHERE key = ?',
        variables: <Variable<Object>>[Variable<String>(key)],
      ).getSingle();
      expect(persisted.read<String>('value'), 'retain-this-value');
      final auditRows = await fixture.database.customSelect(
        "SELECT COUNT(*) AS row_count FROM audit_logs "
        "WHERE entity_type = 'database' AND entity_id = ? "
        "AND action = 'delete_key'",
        variables: <Variable<Object>>[Variable<String>(key)],
      ).getSingle();
      expect(auditRows.read<int>('row_count'), 0);
    },
  );

  testWidgets(
    'M03 stale selected key removal completes and refreshes the database browser',
    (tester) async {
      m03UseWideView(tester);
      final fixture = await m03OpenWidgetFixture(tester);
      const key = 'm03-sys039-stale-selected-key';
      await LocalDatabaseService.setString(key, 'removed-before-confirm');

      await tester.pumpWidget(_databaseApp(fixture));
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(
        tester.element(find.byType(DatabasePage)),
      );
      await _unlockDatabase(tester, tr);
      expect(
        await tester.runAsync(() => fixture.store.security
            .authorizeSensitiveAction(
              action: SensitiveAction.databaseDestructive,
              password: M03Fixture.ownerPassword,
            )),
        isTrue,
      );

      await tester.tap(find.text(key));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(tr.text('delete_selected_table_key')));
      await tester.pumpAndSettle();
      await LocalDatabaseService.deleteString(key);
      await tester.tap(find.widgetWithText(FilledButton, tr.text('delete_key')));
      await tester.pumpAndSettle();

      expect(find.text(key), findsNothing);
      final persisted = await fixture.database.customSelect(
        'SELECT COUNT(*) AS row_count FROM local_key_values WHERE key = ?',
        variables: <Variable<Object>>[Variable<String>(key)],
      ).getSingle();
      final auditRows = await fixture.database.customSelect(
        "SELECT COUNT(*) AS row_count FROM audit_logs "
        "WHERE entity_type = 'database' AND entity_id = ? "
        "AND action = 'delete_key'",
        variables: <Variable<Object>>[Variable<String>(key)],
      ).getSingle();
      expect(persisted.read<int>('row_count'), 0);
      expect(auditRows.read<int>('row_count'), 1);
    },
  );

  testWidgets(
    'M03 deleting the selected store-profile key refreshes the runtime consumer',
    (tester) async {
      m03UseWideView(tester);
      final fixture = await m03OpenWidgetFixture(tester);
      const key = 'store_profile_v5';
      await LocalDatabaseService.setString(
        key,
        jsonEncode(fixture.store.storeProfile.toJson()),
      );
      expect(fixture.store.storeProfile.name, 'M03 isolated store');

      await tester.pumpWidget(_databaseApp(fixture));
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(
        tester.element(find.byType(DatabasePage)),
      );
      await _unlockDatabase(tester, tr);
      expect(
        await tester.runAsync(() => fixture.store.security
            .authorizeSensitiveAction(
              action: SensitiveAction.databaseDestructive,
              password: M03Fixture.ownerPassword,
            )),
        isTrue,
      );

      await tester.tap(find.text(key));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(tr.text('delete_selected_table_key')));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, tr.text('delete_key')));
      await tester.pumpAndSettle();

      final rows = await fixture.database.customSelect(
        'SELECT key FROM local_key_values WHERE key = ?',
        variables: <Variable<Object>>[Variable<String>(key)],
      ).get();
      expect(rows, isEmpty);
      expect(fixture.store.storeProfile.name, 'Ventio');
      final auditRows = await fixture.database.customSelect(
        "SELECT COUNT(*) AS row_count FROM audit_logs "
        "WHERE entity_type = 'database' AND entity_id = ? "
        "AND action = 'delete_key'",
        variables: <Variable<Object>>[Variable<String>(key)],
      ).getSingle();
      expect(auditRows.read<int>('row_count'), 1);
    },
  );

  testWidgets(
    'M03 database-key deletion leaves durable deletion before a failed audit write',
    (tester) async {
      m03UseWideView(tester);
      final fixture = await m03OpenWidgetFixture(tester);
      const key = 'm03-sys039-audit-failure-key';
      await LocalDatabaseService.setString(key, 'delete-before-audit');
      await fixture.database.customStatement('''
        CREATE TRIGGER m03_fail_sys039_delete_audit
        BEFORE INSERT ON audit_logs
        WHEN NEW.entity_type = 'database'
          AND NEW.entity_id = '$key'
          AND NEW.action = 'delete_key'
        BEGIN
          SELECT RAISE(ABORT, 'M03 injected database deletion audit failure');
        END;
      ''');

      await tester.pumpWidget(_databaseApp(fixture));
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(
        tester.element(find.byType(DatabasePage)),
      );
      await _unlockDatabase(tester, tr);
      expect(
        await tester.runAsync(() => fixture.store.security
            .authorizeSensitiveAction(
              action: SensitiveAction.databaseDestructive,
              password: M03Fixture.ownerPassword,
            )),
        isTrue,
      );

      await tester.tap(find.text(key));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(tr.text('delete_selected_table_key')));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, tr.text('delete_key')));
      await tester.pumpAndSettle();

      expect(
        tester.takeException().toString(),
        contains('M03 injected database deletion audit failure'),
      );
      expect(find.text(key), findsOneWidget);
      final persisted = await fixture.database.customSelect(
        'SELECT COUNT(*) AS row_count FROM local_key_values WHERE key = ?',
        variables: <Variable<Object>>[Variable<String>(key)],
      ).getSingle();
      final auditRows = await fixture.database.customSelect(
        "SELECT COUNT(*) AS row_count FROM audit_logs "
        "WHERE entity_type = 'database' AND entity_id = ? "
        "AND action = 'delete_key'",
        variables: <Variable<Object>>[Variable<String>(key)],
      ).getSingle();
      expect(persisted.read<int>('row_count'), 0);
      expect(auditRows.read<int>('row_count'), 0);
    },
  );
}
