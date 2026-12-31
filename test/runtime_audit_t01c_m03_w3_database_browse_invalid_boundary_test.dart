import 'package:drift/drift.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/features/database/database_page.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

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
    'M03 database browser displays malformed JSON as a scalar without changing it',
    (tester) async {
      m03UseWideView(tester);
      final fixture = await m03OpenWidgetFixture(tester);
      const key = 'm03-sys034-invalid-json';
      const malformed = '{"broken": [1, 2';
      await LocalDatabaseService.setString(key, malformed);

      await tester.pumpWidget(
        m03App(Scaffold(body: DatabasePage(store: fixture.store))),
      );
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(
        tester.element(find.byType(DatabasePage)),
      );
      await _unlockDatabase(tester, tr);
      await tester.tap(find.text(key));
      await tester.pumpAndSettle();

      expect(find.text(malformed), findsOneWidget);
      expect(
        find.text(tr.format('records_count', {'count': 1})),
        findsOneWidget,
      );
      final persisted = await fixture.database.customSelect(
        'SELECT value FROM local_key_values WHERE key = ?',
        variables: <Variable<Object>>[Variable<String>(key)],
      ).getSingle();
      expect(persisted.read<String>('value'), malformed);
    },
  );
}
