import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/features/database/database_page.dart';
import 'package:ventio/models/sensitive_action.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  testWidgets('SYS-037 database add refreshes the catalog domain',
      (tester) async {
    m03UseWideView(tester);
    final directory = Directory.systemTemp.createTempSync(
      'm03-w2-database-add-restart-',
    );
    final databaseFile = File('${directory.path}/database.sqlite');
    var fixture = (await tester.runAsync(
      () => M03Fixture.open(file: databaseFile),
    ))!;
    addTearDown(() async {
      await fixture.close();
      directory.deleteSync(recursive: true);
    });
    const tableKey = 'product_categories_v1';
    const seededId = 'm03-database-add-seed-category';
    const addedId = 'm03-database-added-category';
    await LocalDatabaseService.setString(
      tableKey,
      jsonEncode(<Map<String, String>>[
        <String, String>{
          'id': seededId,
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

    final tableSearch = find.byWidgetPredicate(
      (widget) => widget is TextField &&
          widget.decoration?.hintText == tr.text('search_tables'),
    );
    await tester.enterText(tableSearch, tableKey);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, tableKey));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(PopupMenuButton<String>).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text(tr.text('add_record')));
    await tester.pumpAndSettle();

    Future<void> enterColumn(String column, String value) async {
      final field = find.byWidgetPredicate(
        (widget) => widget is TextField &&
            widget.decoration?.labelText == column,
      );
      await tester.enterText(field, value);
    }

    await enterColumn('id', addedId);
    await enterColumn('code', 'M03-ADDED');
    await enterColumn('nameEn', 'Added from database admin');
    await enterColumn('nameAr', 'من قاعدة البيانات');
    await tester.tap(find.widgetWithText(FilledButton, tr.text('add_record')));
    await tester.pumpAndSettle();
    final addedCategory = fixture.store.catalog.categories
        .singleWhere((item) => item.id == addedId);
    expect(addedCategory.nameEn, 'Added from database admin');
    expect(addedCategory.nameAr, 'من قاعدة البيانات');
    expect(addedCategory.code, 'M03-ADDED');
    final durableCategories = jsonDecode(
      await LocalDatabaseService.getString(tableKey) ?? '[]',
    ) as List<dynamic>;
    expect(
      durableCategories.any((row) =>
          (row as Map<String, dynamic>)['id'] == addedId),
      isTrue,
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
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await tester.runAsync(fixture.close);
    fixture = (await tester.runAsync(
      () => M03Fixture.open(file: databaseFile),
    ))!;
    final reopenedCategory = fixture.store.catalog.categories
        .singleWhere((item) => item.id == addedId);
    expect(reopenedCategory.nameEn, 'Added from database admin');
    expect(reopenedCategory.nameAr, 'من قاعدة البيانات');
    expect(reopenedCategory.code, 'M03-ADDED');
    final reopenedDurable = await fixture.database.customSelect(
      'SELECT value FROM settings WHERE key = ?',
      variables: const <Variable<Object>>[
        Variable.withString(tableKey),
      ],
    ).getSingle();
    final reopenedRows = jsonDecode(reopenedDurable.read<String>('value'))
        as List<dynamic>;
    expect(
      reopenedRows.singleWhere(
        (row) => (row as Map<String, dynamic>)['id'] == addedId,
      ),
      containsPair('nameEn', 'Added from database admin'),
    );
    final reopenedAuditRows = await fixture.database.customSelect(
      'SELECT COUNT(*) AS count FROM audit_logs '
      'WHERE entity_type = ? AND entity_id = ? AND action = ?',
      variables: const <Variable<Object>>[
        Variable.withString('database'),
        Variable.withString(tableKey),
        Variable.withString('raw_write'),
      ],
    ).getSingle();
    expect(reopenedAuditRows.read<int>('count'), 1);
  });
}
