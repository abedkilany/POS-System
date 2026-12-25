import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/features/database/database_page.dart';
import 'package:ventio/models/sensitive_action.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

Map<String, String> _categoryRow(String id, String name) => <String, String>{
      'id': id,
      'nameEn': name,
      'nameAr': '',
      'code': id.toUpperCase(),
      'createdAt': '',
      'updatedAt': '',
      'deletedAt': '',
      'deviceId': '',
      'syncStatus': 'synced',
      'storeId': '',
      'branchId': '',
      'lastModifiedByDeviceId': '',
    };

void main() {
  testWidgets('SYS-012 stale row delete overwrites an interleaved add',
      (tester) async {
    m03UseWideView(tester);
    final fixture = await m03OpenWidgetFixture(tester);
    const tableKey = 'product_categories_v1';
    const firstId = 'm03-delete-interleave-first';
    const secondId = 'm03-delete-interleave-second';
    const concurrentId = 'm03-delete-interleave-concurrent';
    await LocalDatabaseService.setString(
      tableKey,
      jsonEncode(<Map<String, String>>[
        _categoryRow(firstId, 'M03 first category'),
        _categoryRow(secondId, 'M03 second category'),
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

    await tester.enterText(
      find.byWidgetPredicate(
        (widget) => widget is TextField &&
            widget.decoration?.hintText == tr.text('search_tables'),
      ),
      tableKey,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, tableKey));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip(tr.text('delete_record')).first);
    await tester.pumpAndSettle();

    await LocalDatabaseService.setString(
      tableKey,
      jsonEncode(<Map<String, String>>[
        _categoryRow(firstId, 'M03 first category'),
        _categoryRow(secondId, 'M03 second category'),
        _categoryRow(concurrentId, 'M03 concurrent category'),
      ]),
    );
    await tester.tap(find.widgetWithText(FilledButton, tr.text('delete')));
    await tester.pumpAndSettle();

    final durableRows = jsonDecode(
      await LocalDatabaseService.getString(tableKey) ?? '[]',
    ) as List<dynamic>;
    expect(durableRows, hasLength(1));
    expect((durableRows.single as Map<String, dynamic>)['id'], secondId);
    expect(
      durableRows.any(
        (row) => (row as Map<String, dynamic>)['id'] == concurrentId,
      ),
      isFalse,
    );
    expect(
      fixture.store.catalog.categories.map((item) => item.id),
      <String>[secondId],
    );
    final auditRows = await fixture.database.customSelect(
      'SELECT COUNT(*) AS count FROM audit_logs '
      'WHERE entity_type = ? AND entity_id = ? AND action = ?',
      variables: const <Variable<Object>>[
        Variable.withString('database'),
        Variable.withString(tableKey),
        Variable.withString('raw_write'),
      ],
    ).getSingle();
    expect(auditRows.read<int>('count'), 1);
  });
}
