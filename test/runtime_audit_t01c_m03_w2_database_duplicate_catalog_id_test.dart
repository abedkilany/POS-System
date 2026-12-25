import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/features/database/database_page.dart';
import 'package:ventio/models/sensitive_action.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

Future<void> _addCatalogRow(
  WidgetTester tester,
  AppLocalizations tr, {
  required String id,
  required String name,
}) async {
  await tester.tap(find.byType(PopupMenuButton<String>).first);
  await tester.pumpAndSettle();
  await tester.tap(find.text(tr.text('add_record')));
  await tester.pumpAndSettle();
  for (final entry in <String, String>{'id': id, 'nameEn': name}) {
    final field = find.byWidgetPredicate(
      (widget) => widget is TextField &&
          widget.decoration?.labelText == entry.key,
    );
    await tester.enterText(field, entry.value);
  }
  await tester.tap(find.widgetWithText(FilledButton, tr.text('add_record')));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('SYS-037 database add accepts a duplicate catalog ID',
      (tester) async {
    m03UseWideView(tester);
    final fixture = (await tester.runAsync(() => M03Fixture.open()))!;
    const tableKey = 'product_categories_v1';
    const duplicateId = 'm03-duplicate-category-id';
    await LocalDatabaseService.setString(
      tableKey,
      jsonEncode(<Map<String, String>>[
        <String, String>{
          'id': duplicateId,
          'nameEn': 'Existing category',
          'nameAr': '',
          'code': 'M03-EXISTING',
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

    final tableSearch = find.byWidgetPredicate(
      (widget) => widget is TextField &&
          widget.decoration?.hintText == tr.text('search_tables'),
    );
    await tester.enterText(tableSearch, tableKey);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, tableKey));
    await tester.pumpAndSettle();
    await _addCatalogRow(tester, tr,
        id: duplicateId, name: 'Second category with same ID');

    final records = jsonDecode(
      await LocalDatabaseService.getString(tableKey) ?? '[]',
    ) as List<dynamic>;
    expect(
      records.where((row) =>
          (row as Map<String, dynamic>)['id'] == duplicateId),
      hasLength(2),
    );
    expect(
      fixture.store.catalog.categories.where((item) => item.id == duplicateId),
      hasLength(2),
    );
  });
}
