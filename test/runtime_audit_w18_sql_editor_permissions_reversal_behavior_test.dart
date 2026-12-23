import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/database_sql_editor_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';
import 'package:ventio/features/database/database_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Future<VentioDriftDatabase> _openDatabase(File file) async {
  final db = VentioDriftDatabase(NativeDatabase(file));
  await db.initializeFoundation();
  await db.customStatement(
    'CREATE TABLE audit_permission_fixture (id INTEGER PRIMARY KEY, value TEXT NOT NULL)',
  );
  await db.customStatement(
    "INSERT INTO audit_permission_fixture (id, value) VALUES (1, 'original'), (2, 'untouched')",
  );
  SqliteMigrationManager.useDatabaseForTesting(db);
  return db;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('write mode still blocks schema destruction and leaves table readable',
      () async {
    final directory = await Directory.systemTemp.createTemp('t01c_w18_sql_acl_');
    final file = File('${directory.path}/isolated.sqlite');
    VentioDriftDatabase? db;
    try {
      db = await _openDatabase(file);
      await expectLater(
        DatabaseSqlEditorService.runScript(
          'DROP TABLE audit_permission_fixture',
          allowWrites: true,
        ),
        throwsArgumentError,
      );
      final row = await db.customSelect(
        'SELECT value FROM audit_permission_fixture WHERE id = 1',
      ).getSingle();
      expect(row.data['value'], 'original');
    } finally {
      if (db != null && identical(SqliteMigrationManager.database, db)) {
        await SqliteMigrationManager.shutdown(maxAttempts: 1);
      } else {
        await db?.close();
      }
      await directory.delete(recursive: true);
    }
  });

  testWidgets('database view permission cannot enable SQL write mode',
      (tester) async {
    final store = await support.readyPhase5SqliteStore();
    addTearDown(support.shutdownPhase5SqliteStoreForTesting);
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final db = SqliteMigrationManager.database!;
    await db.customStatement(
      'CREATE TABLE w18_read_only_fixture (id INTEGER PRIMARY KEY, value TEXT)',
    );
    await db.customStatement(
      "INSERT INTO w18_read_only_fixture VALUES (1, 'original')",
    );

    Widget app() => MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const [Locale('en'), Locale('ar')],
      home: Scaffold(body: DatabasePage(store: store)),
    );
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    final tr = AppLocalizations.of(tester.element(find.byType(DatabasePage)));
    final unlockDialog = find.byType(AlertDialog);
    await tester.enterText(
      find.descendant(of: unlockDialog, matching: find.byType(TextField)),
      'OwnerPass123',
    );
    await tester.tap(find.widgetWithText(FilledButton, tr.text('unlock')));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(PopupMenuButton<String>).first);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(PopupMenuItem<String>, tr.text('sql_editor')));
    await tester.pumpAndSettle();

    final writeMode = find.widgetWithText(FilterChip, tr.text('write_mode'));
    expect(tester.widget<FilterChip>(writeMode).onSelected, isNotNull);
    await tester.tap(writeMode);
    await tester.pumpAndSettle();
    expect(tester.widget<FilterChip>(writeMode).selected, isTrue);

    await store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'w18-database-reader',
        fullName: 'Database reader',
        username: 'w18-reader',
        passwordHash: '',
        roleId: 'w18-read-only',
        extraPermissions: {AppPermission.databaseView},
      ),
      currentRole: 'w18-read-only',
      permissions: {AppPermission.databaseView},
      rememberLogin: false,
    );
    expect(store.security.hasPermission(AppPermission.databaseView), isTrue);
    expect(store.security.canManageDatabase, isFalse);
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    final chip = tester.widget<FilterChip>(writeMode);
    expect(chip.onSelected, isNull);
    expect(chip.selected, isFalse);

    await tester.enterText(
      find.widgetWithText(TextField, tr.text('sql_editor')),
      "UPDATE w18_read_only_fixture SET value = 'changed' WHERE id = 1",
    );
    // The mounted editor may retain a stale local mode until the run guard.
    await tester.tap(find.widgetWithIcon(FilledButton, Icons.play_arrow));
    await tester.pumpAndSettle();
    expect(find.textContaining(tr.text('enable_execute_writes_first')), findsOneWidget);
    final row = await db.customSelect(
      'SELECT value FROM w18_read_only_fixture WHERE id = 1',
    ).getSingle();
    expect(row.data['value'], 'original');
  });

  test('a corrective SQL write reverses its prior row edit durably', () async {
    final directory = await Directory.systemTemp.createTemp('t01c_w18_sql_reverse_');
    final file = File('${directory.path}/isolated.sqlite');
    VentioDriftDatabase? db;
    try {
      db = await _openDatabase(file);
      await DatabaseSqlEditorService.runScript(
        "UPDATE audit_permission_fixture SET value = 'temporary' WHERE id = 1",
        allowWrites: true,
      );
      await DatabaseSqlEditorService.runScript(
        "UPDATE audit_permission_fixture SET value = 'original' WHERE id = 1",
        allowWrites: true,
      );
      final restored = await db.customSelect(
        'SELECT value FROM audit_permission_fixture WHERE id = 1',
      ).getSingle();
      final unrelated = await db.customSelect(
        'SELECT value FROM audit_permission_fixture WHERE id = 2',
      ).getSingle();
      expect(restored.data['value'], 'original');
      expect(unrelated.data['value'], 'untouched');

      await SqliteMigrationManager.shutdown(maxAttempts: 1);
      db = null;
      final reopened = VentioDriftDatabase(NativeDatabase(file));
      try {
        await reopened.initializeFoundation();
        final afterRestart = await reopened.customSelect(
          'SELECT value FROM audit_permission_fixture WHERE id = 1',
        ).getSingle();
        expect(afterRestart.data['value'], 'original');
      } finally {
        await reopened.close();
      }
    } finally {
      if (db != null && identical(SqliteMigrationManager.database, db)) {
        await SqliteMigrationManager.shutdown(maxAttempts: 1);
      } else {
        await db?.close();
      }
      await directory.delete(recursive: true);
    }
  });
}
