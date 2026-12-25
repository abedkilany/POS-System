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
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('SYS-037 stale concurrent add loses a row, then reverses blank row',
      (tester) async {
    m03UseWideView(tester);
    final fixture = await m03OpenWidgetFixture(tester);
    const tableKey = 'product_categories_v1';
    await LocalDatabaseService.setString(
      tableKey,
      jsonEncode(<Map<String, String>>[
        <String, String>{
          'id': 'm03-boundary-seed-category',
          'nameEn': 'Seed category',
          'nameAr': 'M03 seed',
          'code': 'M03-SEED',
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
    await tester.tap(find.byType(PopupMenuButton<String>).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text(tr.text('add_record')));
    await tester.pumpAndSettle();

    for (final column in const <String>['id', 'nameEn', 'nameAr']) {
      final field = find.byWidgetPredicate(
        (widget) => widget is TextField &&
            widget.decoration?.labelText == column,
      );
      await tester.enterText(field, '');
    }
    await LocalDatabaseService.setString(
      tableKey,
      jsonEncode(<Map<String, String>>[
        <String, String>{
          'id': 'm03-boundary-seed-category',
          'nameEn': 'Seed category',
          'nameAr': 'M03 seed',
          'code': 'M03-SEED',
          'createdAt': '',
          'updatedAt': '',
          'deletedAt': '',
          'deviceId': '',
          'syncStatus': 'synced',
          'storeId': '',
          'branchId': '',
          'lastModifiedByDeviceId': '',
        },
        <String, String>{
          'id': 'm03-interleaved-category',
          'nameEn': 'Concurrent category',
          'nameAr': 'M03 concurrent',
          'code': 'M03-CONCURRENT',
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
    await tester.tap(find.widgetWithText(FilledButton, tr.text('add_record')));
    await tester.pumpAndSettle();

    final rows = jsonDecode(
      await LocalDatabaseService.getString(tableKey) ?? '[]',
    ) as List<dynamic>;
    expect(rows, hasLength(2));
    expect(
      (rows.first as Map<String, dynamic>)['id'],
      'm03-boundary-seed-category',
    );
    final added = rows.last as Map<String, dynamic>;
    expect(added['id'], '');
    expect(added['nameEn'], '');
    expect(added['nameAr'], '');
    expect(rows.any((row) =>
        (row as Map<String, dynamic>)['id'] == 'm03-interleaved-category'),
        isFalse);

    await tester.tap(find.byTooltip(tr.text('delete_record')).last);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, tr.text('delete')));
    await tester.pumpAndSettle();
    final reversedRows = jsonDecode(
      await LocalDatabaseService.getString(tableKey) ?? '[]',
    ) as List<dynamic>;
    expect(reversedRows, hasLength(1));
    expect((reversedRows.single as Map<String, dynamic>)['id'],
        'm03-boundary-seed-category');
    final rawWriteAudits = await fixture.database.customSelect(
      'SELECT COUNT(*) AS count FROM audit_logs '
      'WHERE entity_type = ? AND entity_id = ? AND action = ?',
      variables: const <Variable<Object>>[
        Variable.withString('database'),
        Variable.withString(tableKey),
        Variable.withString('raw_write'),
      ],
    ).getSingle();
    expect(rawWriteAudits.read<int>('count'), 2);
  });
}
