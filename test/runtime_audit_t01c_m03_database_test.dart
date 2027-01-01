import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/models/product.dart';
import 'package:ventio/models/sensitive_action.dart';
import 'package:ventio/features/database/database_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

Widget _databaseApp(M03Fixture fixture) =>
    m03App(Scaffold(body: DatabasePage(store: fixture.store)));

Future<void> _unlock(WidgetTester tester, AppLocalizations tr) async {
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
  expect(dialog, findsNothing);
}

Future<void> _enterEditor(WidgetTester tester, AppLocalizations tr) async {
  await tester.tap(find.byType(PopupMenuButton<String>).first);
  await tester.pumpAndSettle();
  await tester.tap(find.widgetWithText(PopupMenuItem<String>, tr.text('sql_editor')));
  await tester.pumpAndSettle();
}

Future<void> _enterSql(WidgetTester tester, AppLocalizations tr, String sql) =>
    tester.enterText(find.widgetWithText(TextField, tr.text('sql_editor')), sql);

Future<M03Fixture> _openDatabaseFixture() async {
  final fixture = await M03Fixture.open();
  await fixture.database.customStatement(
    'CREATE TABLE m03_database_fixture (id INTEGER PRIMARY KEY, label TEXT NOT NULL)',
  );
  await fixture.database.customStatement(
    "INSERT INTO m03_database_fixture VALUES (1, 'M03 oak'), (2, 'M03 cedar')",
  );
  return fixture;
}

Future<M03Fixture> _openFileDatabaseFixture(File file) async {
  final fixture = await M03Fixture.open(file: file);
  await fixture.database.customStatement(
    'CREATE TABLE m03_database_fixture (id INTEGER PRIMARY KEY, label TEXT NOT NULL)',
  );
  await fixture.database.customStatement(
    "INSERT INTO m03_database_fixture VALUES (1, 'M03 oak'), (2, 'M03 cedar')",
  );
  return fixture;
}

void main() {
  testWidgets('M03 read-only SQL returns the selected durable row and exports that result',
      (tester) async {
    m03UseWideView(tester);
    final fixture = (await tester.runAsync(_openDatabaseFixture))!;
    final directory = Directory.systemTemp.createTempSync('m03-sql-result-');
    addTearDown(() => directory.deleteSync(recursive: true));
    final output = File('${directory.path}/query.json');
    final picker = M03SavePicker(output.path);
    m03UsePicker(picker);
    await tester.pumpWidget(_databaseApp(fixture));
    await tester.pumpAndSettle();
    final tr = AppLocalizations.of(tester.element(find.byType(DatabasePage)));
    await _unlock(tester, tr);
    await _enterEditor(tester, tr);

    expect(
      await tester.runAsync(() => fixture.store.security.authorizeSensitiveAction(
        action: SensitiveAction.rolesManage,
        password: M03Fixture.ownerPassword,
      )),
      isTrue,
    );
    await fixture.store.security.addOrUpdateRole(const UserRole(
      id: 'm03-read-only',
      name: 'M03 read-only',
      permissions: {AppPermission.databaseView},
    ));
    await fixture.store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'm03-reader',
        fullName: 'M03 database reader',
        username: 'm03-reader',
        passwordHash: '',
        roleId: 'm03-read-only',
      ),
      currentRole: 'm03-read-only',
      permissions: {AppPermission.databaseView},
      rememberLogin: false,
    );
    await tester.pumpWidget(_databaseApp(fixture));
    await tester.pumpAndSettle();

    expect(fixture.store.security.hasPermission(AppPermission.databaseView), isTrue);
    expect(fixture.store.security.canManageDatabase, isFalse);
    await _enterSql(
      tester,
      tr,
      'SELECT id, label FROM m03_database_fixture WHERE id = 2',
    );
    await tester.tap(find.widgetWithText(FilledButton, tr.text('run_query')));
    await tester.pumpAndSettle();
    expect(find.text('M03 cedar'), findsOneWidget);
    expect(find.text('M03 oak'), findsNothing);
    expect(find.text('1 row(s)'), findsOneWidget);

    await tester.tap(find.byTooltip(tr.text('export_sql_result')));
    await tester.pumpAndSettle();
    final jsonAction = find.widgetWithText(InkWell, 'JSON');
    final contents = await tester.runAsync(() async {
      await tester.tap(jsonAction);
      return m03ReadWrittenJson(output);
    });
    await tester.pumpAndSettle();
    expect(picker.requests.single, endsWith('.json'));
    expect(contents, [
      {'id': 2, 'label': 'M03 cedar'},
    ]);
    final rows = await fixture.database.customSelect(
      'SELECT id, label FROM m03_database_fixture ORDER BY id',
    ).get();
    expect(rows.map((row) => row.data), [
      {'id': 1, 'label': 'M03 oak'},
      {'id': 2, 'label': 'M03 cedar'},
    ]);
  });

  testWidgets('M03 SQL result export remains readable after a fresh app store reopen',
      (tester) async {
    m03UseWideView(tester);
    final directory = Directory.systemTemp.createTempSync('m03-sql-restart-');
    addTearDown(() => directory.deleteSync(recursive: true));
    final databaseFile = File('${directory.path}/store.sqlite');
    final fixture = (await tester
        .runAsync(() => _openFileDatabaseFixture(databaseFile)))!;
    final output = File('${directory.path}/query.json');
    final picker = M03SavePicker(output.path);
    m03UsePicker(picker);
    await tester.pumpWidget(_databaseApp(fixture));
    await tester.pumpAndSettle();
    final tr = AppLocalizations.of(tester.element(find.byType(DatabasePage)));
    await _unlock(tester, tr);
    await _enterEditor(tester, tr);
    expect(
      await tester.runAsync(() => fixture.store.security.authorizeSensitiveAction(
        action: SensitiveAction.rolesManage,
        password: M03Fixture.ownerPassword,
      )),
      isTrue,
    );
    await fixture.store.security.addOrUpdateRole(const UserRole(
      id: 'm03-sql-restart-reader',
      name: 'M03 SQL restart reader',
      permissions: {AppPermission.databaseView},
    ));
    await fixture.store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'm03-sql-restart-reader',
        fullName: 'M03 SQL restart reader',
        username: 'm03-sql-restart-reader',
        passwordHash: '',
        roleId: 'm03-sql-restart-reader',
      ),
      currentRole: 'm03-sql-restart-reader',
      permissions: {AppPermission.databaseView},
      rememberLogin: false,
    );
    await tester.pumpWidget(_databaseApp(fixture));
    await tester.pumpAndSettle();
    await _enterSql(
      tester,
      tr,
      'SELECT id, label FROM m03_database_fixture WHERE id = 2',
    );
    await tester.tap(find.widgetWithText(FilledButton, tr.text('run_query')));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip(tr.text('export_sql_result')));
    await tester.pumpAndSettle();
    final jsonAction = find.widgetWithText(InkWell, 'JSON');
    await tester.runAsync(() async {
      await tester.tap(jsonAction);
      await m03ReadWrittenJson(output);
    });
    await tester.pumpAndSettle();
    expect(output.existsSync(), isTrue);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(fixture.close);
    final reopened =
        (await tester.runAsync(() => M03Fixture.open(file: databaseFile)))!;
    final exportedRows =
        jsonDecode(await output.readAsString()) as List<dynamic>;
    expect(exportedRows, [
      {'id': 2, 'label': 'M03 cedar'},
    ]);
    expect(
      (await reopened.database.customSelect(
        'SELECT id, label FROM m03_database_fixture ORDER BY id',
      ).get())
          .map((row) => row.data),
      [
        {'id': 1, 'label': 'M03 oak'},
        {'id': 2, 'label': 'M03 cedar'},
      ],
    );
    await tester.runAsync(reopened.close);
  });

  testWidgets('M03 database route denies a session without database grants',
      (tester) async {
    m03UseWideView(tester);
    final fixture = (await tester.runAsync(_openDatabaseFixture))!;
    await fixture.store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'm03-no-database',
        fullName: 'M03 unrelated role',
        username: 'm03-unrelated',
        passwordHash: '',
        roleId: 'm03-no-database',
      ),
      currentRole: 'm03-no-database',
      permissions: const <String>{},
      rememberLogin: false,
    );
    expect(fixture.store.security.hasPermission(AppPermission.databaseView), isFalse);
    expect(fixture.store.security.canManageDatabase, isFalse);
    await tester.pumpWidget(_databaseApp(fixture));
    await tester.pumpAndSettle();
    final tr = AppLocalizations.of(tester.element(find.byType(DatabasePage)));
    // Cancel the generic password prompt if the screen displays it; the route
    // itself must still deny this session.
    final dialog = find.byType(AlertDialog);
    if (dialog.evaluate().isNotEmpty) {
      await tester.tap(
        find.descendant(of: dialog, matching: find.text(tr.text('cancel'))),
      );
      await tester.pumpAndSettle();
    }
    expect(find.text(tr.text('no_access_database_tools')), findsOneWidget);
    expect(find.byType(PopupMenuButton<String>), findsNothing);
    expect(find.byTooltip(tr.text('export_sql_result')), findsNothing);
  });

  testWidgets('M03 confirmed SQL write updates one fixture row and records its audit event',
      (tester) async {
    m03UseWideView(tester);
    final fixture = (await tester.runAsync(_openDatabaseFixture))!;
    await tester.pumpWidget(_databaseApp(fixture));
    await tester.pumpAndSettle();
    final tr = AppLocalizations.of(tester.element(find.byType(DatabasePage)));
    await _unlock(tester, tr);
    await _enterEditor(tester, tr);
    await tester.tap(find.widgetWithText(FilterChip, tr.text('write_mode')));
    await tester.pumpAndSettle();
    await _enterSql(
      tester,
      tr,
      "UPDATE m03_database_fixture SET label = 'M03 ash' WHERE id = 1",
    );
    await tester.tap(find.widgetWithText(FilledButton, tr.text('execute_sql')));
    await tester.pumpAndSettle();
    expect(find.text(tr.text('execute_sql_changes')), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, tr.text('execute')));
    await tester.pumpAndSettle();
    expect(find.text('Statement executed successfully.'), findsOneWidget);
    final rows = await fixture.database.customSelect(
      'SELECT id, label FROM m03_database_fixture ORDER BY id',
    ).get();
    expect(rows.map((row) => row.data), [
      {'id': 1, 'label': 'M03 ash'},
      {'id': 2, 'label': 'M03 cedar'},
    ]);
    final audit = await fixture.database.customSelect(
      "SELECT details FROM audit_logs WHERE action = 'sql_write' "
      "AND entity_type = 'database'",
    ).getSingle();
    final receipt = await fixture.database.customSelect(
      'SELECT intent FROM sql_editor_receipts_v1',
    ).getSingle();
    expect(audit.read<String>('details'),
        'operationId=${receipt.read<String>('intent')};statementCount=1');
  });

  testWidgets('M03 mounted SQL writer refreshes actual catalog and profile consumers across selected keys',
      (tester) async {
    m03UseWideView(tester);
    const selected = '000_sql_cross_module_neighbor';
    const target = 'PR-SQL-CROSS-A';
    const neighbor = 'PR-SQL-CROSS-B';
    const profileKey = 'store_profile_v5';
    final fixture = (await tester.runAsync(() async {
      final f = await M03Fixture.open();
      final identity = f.store.runtime.identity;
      Product product(String id, String name, String code) => Product(
        id: id, name: name, code: code, price: 12, cost: 7, stock: 0,
        category: 'General', trackStock: false, storeId: identity.storeId,
        branchId: identity.branchId,
      );
      await LocalDatabaseService.upsertBusinessEntityJsons('products_v4', [
        product(target, 'Before SQL', 'CROSS-A').toJson(),
        product(neighbor, 'Untouched product', 'CROSS-B').toJson(),
      ]);
      await LocalDatabaseService.setString(selected, 'unchanged scalar');
      await LocalDatabaseService.setString(profileKey,
          jsonEncode(f.store.runtime.profile.copyWith(name: 'Before SQL store').toJson()));
      await f.store.runtime.refreshAfterDatabaseChange('products_v4');
      await f.store.runtime.refreshAfterDatabaseChange(profileKey);
      // An unrelated, explicitly nonempty durable outbound queue must survive.
      await f.database.customStatement(
          "INSERT INTO sync_events(id,entity_type,entity_id,operation,created_at) "
          "VALUES('cross-pending','product','$neighbor','update','2027-01-01T00:00:00Z')");
      await f.database.customStatement(
          "INSERT INTO pending_sync_changes(id,event_id,entity_type,entity_id,operation,created_at) "
          "VALUES('pending_cross-pending','cross-pending','product','$neighbor','update','2027-01-01T00:00:00Z')");
      await f.database.customStatement(
          "INSERT INTO sync_queue(id,change_id,target,status,created_at,updated_at) "
          "VALUES('cross-queue','cross-pending','host','pending','2027-01-01T00:00:00Z','2027-01-01T00:00:00Z')");
      return f;
    }))!;
    final store = fixture.store;
    final db = fixture.database;
    expect(store.catalog.productById(target)?.name, 'Before SQL');
    expect(store.catalog.productById(neighbor)?.name, 'Untouched product');
    expect(store.runtime.profile.name, 'Before SQL store');
    expect(LocalDatabaseService.getString(selected), 'unchanged scalar');
    final beforeProfile = store.runtime.profile.toJson();
    final afterProfile = {...beforeProfile, 'name': 'After SQL store'};
    final encoded = jsonEncode(afterProfile).replaceAll("'", "''");
    final beforeRevision = store.catalog.productsRevision;
    final neighborBefore = store.catalog.productById(neighbor)!.toJson();
    final pendingBefore = (await db.customSelect(
        'SELECT * FROM pending_sync_changes ORDER BY id').get())
        .map((row) => row.data).toList();
    final queueBefore = (await db.customSelect(
        'SELECT * FROM sync_queue ORDER BY id').get())
        .map((row) => row.data).toList();
    expect(pendingBefore.any((row) => row['id'] == 'pending_cross-pending'), isTrue);
    expect(queueBefore.any((row) => row['id'] == 'cross-queue'), isTrue);

    await tester.pumpWidget(_databaseApp(fixture));
    await tester.pumpAndSettle();
    final tr = AppLocalizations.of(tester.element(find.byType(DatabasePage)));
    await _unlock(tester, tr);
    await _enterEditor(tester, tr);
    await tester.tap(find.widgetWithText(FilterChip, tr.text('write_mode')));
    await tester.pumpAndSettle();
    await _enterSql(tester, tr,
        "UPDATE products SET name='After SQL' WHERE id='$target'; "
        "UPDATE settings SET value='$encoded' WHERE key='$profileKey'");
    await tester.tap(find.widgetWithText(FilledButton, tr.text('execute_sql')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, tr.text('execute')));
    await tester.pumpAndSettle();
    expect(find.text('Statement executed successfully.'), findsWidgets);

    // Independent durable rows and the actual AppStore catalog/runtime
    // consumers must agree without a restart or manual refresh.
    final rows = await db.customSelect(
        "SELECT id,name,code,price,cost FROM products "
        "WHERE id IN ('$target','$neighbor') ORDER BY id").get();
    expect(rows.map((row) => row.data).toList(), [
      {'id': target, 'name': 'After SQL', 'code': 'CROSS-A', 'price': 12.0, 'cost': 7.0},
      {'id': neighbor, 'name': 'Untouched product', 'code': 'CROSS-B', 'price': 12.0, 'cost': 7.0},
    ]);
    expect(store.catalog.productById(target)?.name, 'After SQL');
    expect(store.catalog.productById(neighbor)?.toJson(), neighborBefore);
    expect(store.catalog.productsRevision, greaterThan(beforeRevision));
    expect(store.runtime.profile.toJson(), afterProfile);
    expect(jsonDecode(LocalDatabaseService.getString(profileKey)!), afterProfile);
    final persisted = await db.customSelect(
        "SELECT value FROM settings WHERE key='$profileKey'").getSingle();
    expect(jsonDecode(persisted.read<String>('value')), afterProfile);
    expect(LocalDatabaseService.getString(selected), 'unchanged scalar');
    final audit = await db.customSelect(
        "SELECT entity_id FROM audit_logs WHERE entity_type='database' "
        "AND action='sql_write'").getSingle();
    // The selected admin key was deliberately not either mutation target.
    expect(audit.read<String>('entity_id'), selected);
    expect((await db.customSelect('SELECT * FROM pending_sync_changes ORDER BY id').get())
        .map((row) => row.data).toList(), pendingBefore);
    expect((await db.customSelect('SELECT * FROM sync_queue ORDER BY id').get())
        .map((row) => row.data).toList(), queueBefore);

    // Receipt review refreshes current projections without repeating DML or audit.
    await tester.tap(find.widgetWithText(FilledButton, tr.text('execute_sql')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Check without repeating'));
    await tester.pumpAndSettle();
    expect(find.text('Already committed. No changes repeated.'), findsOneWidget);
    expect(store.catalog.productById(target)?.name, 'After SQL');
    expect(store.runtime.profile.toJson(), afterProfile);
    expect((await db.customSelect('SELECT intent FROM sql_editor_receipts_v1').get()).length, 1);
    expect((await db.customSelect(
        "SELECT id FROM audit_logs WHERE entity_type='database' AND action='sql_write'").get()).length, 1);
  });
}
