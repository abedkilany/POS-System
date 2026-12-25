import 'package:drift/drift.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/features/database/database_page.dart';
import 'package:ventio/models/sensitive_action.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

Future<void> _unlockNextDatabasePage(
  WidgetTester tester,
  AppLocalizations tr,
) async {
  final dialog = find.byType(AlertDialog).first;
  await tester.enterText(
    find.descendant(of: dialog, matching: find.byType(TextField)),
    M03Fixture.ownerPassword,
  );
  final route = ModalRoute.of(tester.element(dialog))!;
  await tester.runAsync(() async {
    await tester.tap(
      find.widgetWithText(FilledButton, tr.text('unlock')).first,
    );
    final timer = Stopwatch()..start();
    while (route.isCurrent && timer.elapsed < const Duration(seconds: 10)) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(route.isCurrent, isFalse);
  });
  await tester.pumpAndSettle();
}

Widget _twoDatabasePages(M03Fixture fixture) => MaterialApp(
      home: Row(
        children: [
          Expanded(
            child: m03App(Scaffold(
              body: DatabasePage(
                key: const ValueKey<String>('m03-database-left'),
                store: fixture.store,
              ),
            )),
          ),
          Expanded(
            child: m03App(Scaffold(
              body: DatabasePage(
                key: const ValueKey<String>('m03-database-right'),
                store: fixture.store,
              ),
            )),
          ),
        ],
      ),
    );

void main() {
  testWidgets(
    'M03 overlapping selected-key confirmations persist both removals and audits',
    (tester) async {
      m03UseWideView(tester);
      final fixture = await m03OpenWidgetFixture(tester);
      const leftKey = 'm03-sys039-concurrent-left-key';
      const rightKey = 'm03-sys039-concurrent-right-key';
      await LocalDatabaseService.setString(leftKey, 'left value');
      await LocalDatabaseService.setString(rightKey, 'right value');

      await tester.pumpWidget(_twoDatabasePages(fixture));
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(
        tester.element(find.byKey(const ValueKey<String>('m03-database-left'))),
      );
      await _unlockNextDatabasePage(tester, tr);
      await _unlockNextDatabasePage(tester, tr);
      expect(
        await tester.runAsync(() => fixture.store.security
            .authorizeSensitiveAction(
              action: SensitiveAction.databaseDestructive,
              password: M03Fixture.ownerPassword,
            )),
        isTrue,
      );

      final leftPage = find.byKey(const ValueKey<String>('m03-database-left'));
      final rightPage = find.byKey(const ValueKey<String>('m03-database-right'));
      await tester.tap(
        find.descendant(of: leftPage, matching: find.text(leftKey)),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: leftPage,
          matching: find.byTooltip(tr.text('delete_selected_table_key')),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(of: rightPage, matching: find.text(rightKey)),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: rightPage,
          matching: find.byTooltip(tr.text('delete_selected_table_key')),
        ),
      );
      await tester.pumpAndSettle();

      final confirms = tester
          .widgetList<FilledButton>(
            find.widgetWithText(FilledButton, tr.text('delete_key')),
          )
          .toList(growable: false);
      expect(confirms, hasLength(2));
      confirms.first.onPressed!.call();
      confirms.last.onPressed!.call();
      await tester.pumpAndSettle();

      for (final key in <String>[leftKey, rightKey]) {
        final persisted = await fixture.database.customSelect(
          'SELECT COUNT(*) AS row_count FROM local_key_values WHERE key = ?',
          variables: <Variable<Object>>[Variable<String>(key)],
        ).getSingle();
        final audit = await fixture.database.customSelect(
          "SELECT COUNT(*) AS row_count FROM audit_logs "
          "WHERE entity_type = 'database' AND entity_id = ? "
          "AND action = 'delete_key'",
          variables: <Variable<Object>>[Variable<String>(key)],
        ).getSingle();
        expect(persisted.read<int>('row_count'), 0);
        expect(audit.read<int>('row_count'), 1);
      }
    },
  );
}
