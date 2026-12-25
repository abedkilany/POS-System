import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/features/database/database_page.dart';
import 'package:ventio/models/sensitive_action.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  testWidgets('SYS-012 row delete persists before a late audit failure',
      (tester) async {
    m03UseWideView(tester);
    final fixture = (await tester.runAsync(() => M03Fixture.open()))!;
    addTearDown(fixture.close);
    const tableKey = 'product_categories_v1';
    const rowId = 'm03-delete-row-audit-failure';
    await LocalDatabaseService.setString(
      tableKey,
      jsonEncode(<Map<String, String>>[
        <String, String>{
          'id': rowId,
          'nameEn': 'M03 retained runtime category',
          'nameAr': '',
          'code': 'M03-DELETE-AUDIT',
          'createdAt': '',
          'updatedAt': '',
          'deletedAt': '',
          'deviceId': '',
          'syncStatus': 'synced',
          'storeId': '',
          'branchId': '',
          'lastModifiedByDeviceId': '',
        },
      ]),
    );
    await fixture.store.runtime.refreshAfterDatabaseChange(tableKey);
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
    await fixture.database.customStatement('''
      CREATE TRIGGER m03_abort_database_row_delete_audit
      BEFORE INSERT ON audit_logs
      WHEN NEW.action = 'raw_write'
      BEGIN
        SELECT RAISE(ABORT, 'M03 injected raw delete audit failure');
      END;
    ''');

    final tableSearch = find.byWidgetPredicate(
      (widget) => widget is TextField &&
          widget.decoration?.hintText == tr.text('search_tables'),
    );
    await tester.enterText(tableSearch, tableKey);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, tableKey));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip(tr.text('delete_record')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, tr.text('delete')));
    await tester.pump();
    await tester.pump();
    final exception = tester.takeException();
    expect(exception, isNotNull);
    expect(exception.toString(), contains('M03 injected raw delete audit failure'));

    final durableRows = jsonDecode(
      await LocalDatabaseService.getString(tableKey) ?? '[]',
    ) as List<dynamic>;
    expect(durableRows, isEmpty);
    expect(fixture.store.catalog.categories.any((item) => item.id == rowId),
        isTrue);
    final auditCount = await fixture.database.customSelect(
      "SELECT COUNT(*) AS count FROM audit_logs WHERE entity_id = ? AND action = 'raw_write'",
      variables: const <Variable<Object>>[Variable.withString(tableKey)],
    ).getSingle();
    expect(auditCount.read<int>('count'), 0);
  });
}
