import 'package:drift/drift.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/features/database/database_page.dart';
import 'package:ventio/models/sensitive_action.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

Future<void> _unlockDatabasePage(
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
                key: const ValueKey<String>('m03-database-same-left'),
                store: fixture.store,
              ),
            )),
          ),
          Expanded(
            child: m03App(Scaffold(
              body: DatabasePage(
                key: const ValueKey<String>('m03-database-same-right'),
                store: fixture.store,
              ),
            )),
          ),
        ],
      ),
    );

void main() {
  testWidgets(
    'M03 overlapping confirmations delete one key and record both audit attempts',
    (tester) async {
      m03UseWideView(tester);
      final fixture = await m03OpenWidgetFixture(tester);
      const key = 'm03-sys039-concurrent-same-key';
      await LocalDatabaseService.setString(key, 'same preimage');

      await tester.pumpWidget(_twoDatabasePages(fixture));
      await tester.pumpAndSettle();
      final left = find.byKey(
        const ValueKey<String>('m03-database-same-left'),
      );
      final right = find.byKey(
        const ValueKey<String>('m03-database-same-right'),
      );
      final tr = AppLocalizations.of(tester.element(left));
      await _unlockDatabasePage(tester, tr);
      await _unlockDatabasePage(tester, tr);
      expect(
        await tester.runAsync(() => fixture.store.security
            .authorizeSensitiveAction(
              action: SensitiveAction.databaseDestructive,
              password: M03Fixture.ownerPassword,
            )),
        isTrue,
      );

      await tester.tap(find.descendant(of: left, matching: find.text(key)));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: left,
          matching: find.byTooltip(tr.text('delete_selected_table_key')),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.descendant(of: right, matching: find.text(key)));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: right,
          matching: find.byTooltip(tr.text('delete_selected_table_key')),
        ),
      );
      await tester.pumpAndSettle();

      final confirmations = tester
          .widgetList<FilledButton>(
            find.widgetWithText(FilledButton, tr.text('delete_key')),
          )
          .toList(growable: false);
      expect(confirmations, hasLength(2));
      confirmations.first.onPressed!.call();
      confirmations.last.onPressed!.call();
      await tester.pumpAndSettle();

      final valueRows = await fixture.database.customSelect(
        'SELECT COUNT(*) AS row_count FROM local_key_values WHERE key = ?',
        variables: <Variable<Object>>[Variable<String>(key)],
      ).getSingle();
      final auditRows = await fixture.database.customSelect(
        "SELECT COUNT(*) AS row_count FROM audit_logs "
        "WHERE entity_type = 'database' AND entity_id = ? "
        "AND action = 'delete_key'",
        variables: <Variable<Object>>[Variable<String>(key)],
      ).getSingle();
      expect(valueRows.read<int>('row_count'), 0);
      expect(auditRows.read<int>('row_count'), 2);
    },
  );
}
