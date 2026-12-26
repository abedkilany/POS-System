import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/settings/settings_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/store_profile.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Widget _settings(AppStore store) => MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const [Locale('en'), Locale('ar'), Locale('fr')],
      home: Scaffold(
        body: SettingsPage(
          onLocaleChanged: (_) {},
          onThemeModeChanged: (_) {},
          themeMode: ThemeMode.system,
          store: store,
        ),
      ),
    );

Future<String?> _persistedProfile() async {
  final row = await SqliteMigrationManager.database!.customSelect(
    "SELECT value FROM settings WHERE key = 'store_profile_v5'",
  ).getSingleOrNull();
  return row?.read<String>('value');
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets('M02-W1 blank branch name leaves Settings profile unchanged', (tester) async {
    tester.view.physicalSize = const Size(1100, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final store = (await tester.runAsync(support.readyPhase5SqliteStore))!;
    const permissions = {AppPermission.settingsView, AppPermission.settingsManage};
    await tester.runAsync(() => store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'm02-w1-branch-editor',
        fullName: 'Branch editor',
        username: 'm02-w1-branch-editor',
        passwordHash: '',
        roleId: 'm02-w1-branch-editor',
        extraPermissions: permissions,
      ),
      currentRole: 'Branch editor',
      permissions: permissions,
      rememberLogin: false,
    ));
    expect(store.security.hasPermission(AppPermission.settingsManage), isTrue);
    final beforeBranches = store.runtime.profile.branches.map((item) => item.toJson()).toList();
    final beforeProfile = await tester.runAsync(_persistedProfile);

    await tester.pumpWidget(_settings(store));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Branches & Warehouses'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Add Branch'));
    await tester.pumpAndSettle();
    final branchDialogTitle = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.text('Add Branch'),
    );
    expect(branchDialogTitle, findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();

    expect(branchDialogTitle, findsOneWidget);
    expect(store.runtime.profile.branches.map((item) => item.toJson()).toList(),
        equals(beforeBranches));
    final afterProfile = await tester.runAsync(_persistedProfile);
    expect(afterProfile, beforeProfile);
  });

  testWidgets('M02-W1 Settings branch create reaches profile and sync payload', (tester) async {
    tester.view.physicalSize = const Size(1100, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final store = (await tester.runAsync(support.readyPhase5SqliteStore))!;
    const permissions = {AppPermission.settingsView, AppPermission.settingsManage};
    await tester.runAsync(() => store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'm02-w1-branch-create-editor',
        fullName: 'Branch create editor',
        username: 'm02-w1-branch-create-editor',
        passwordHash: '',
        roleId: 'm02-w1-branch-create-editor',
        extraPermissions: permissions,
      ),
      currentRole: 'Branch create editor',
      permissions: permissions,
      rememberLogin: false,
    ));
    await tester.pumpWidget(_settings(store));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Branches & Warehouses'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Add Branch'));
    await tester.pumpAndSettle();
    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), 'North Annex');
    await tester.enterText(fields.at(1), 'NORTH-02');
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pump();
    await tester.runAsync(() async {
      final deadline = DateTime.now().add(const Duration(seconds: 5));
      while ((await _persistedProfile())?.contains('NORTH-02') != true) {
        if (DateTime.now().isAfter(deadline)) {
          throw StateError('New branch profile was not persisted before timeout.');
        }
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
    });
    await tester.pumpAndSettle();

    final branch = store.runtime.profile.branches.singleWhere((item) => item.code == 'NORTH-02');
    expect(branch.name, 'North Annex');
    final persistedProfile = jsonDecode((await tester.runAsync(_persistedProfile))!) as Map<String, dynamic>;
    final persistedBranches = persistedProfile['branches'] as List<dynamic>;
    final persistedBranch = persistedBranches
        .cast<Map<String, dynamic>>()
        .singleWhere((item) => item['code'] == 'NORTH-02');
    expect(persistedBranch['name'], 'North Annex');
    final change = store.sync.changes.lastWhere(
      (item) => item.entityType == 'store_profile' && item.entityId == 'store',
    );
    final payloadBranches = change.payload['branches'] as List<dynamic>;
    final payloadBranch = payloadBranches
        .cast<Map<String, dynamic>>()
        .singleWhere((item) => item['code'] == 'NORTH-02');
    expect(payloadBranch['name'], 'North Annex');
  });

  testWidgets(
    'AUD-T01C-M02-W1-SET-003-FA-02 Settings branch edit failure compares UI and durable profile',
    (tester) async {
      tester.view.physicalSize = const Size(1100, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = (await tester.runAsync(support.readyPhase5SqliteStore))!;
      const permissions = {AppPermission.settingsView, AppPermission.settingsManage};
      await tester.runAsync(() async {
        await store.security.applySessionUser(
          activeUser: const AppUser(
            id: 'm02-w1-branch-edit-failure-editor',
            fullName: 'Branch edit failure editor',
            username: 'm02-w1-branch-edit-failure-editor',
            passwordHash: '',
            roleId: 'm02-w1-branch-edit-failure-editor',
            extraPermissions: permissions,
          ),
          currentRole: 'Branch edit failure editor',
          permissions: permissions,
          rememberLogin: false,
        );
        await store.runtime.updateStoreProfile(store.runtime.profile.copyWith(
          branches: const <OrganizationBranch>[
            OrganizationBranch(
              id: 'm02-w1-ui-edit-failure-branch',
              name: 'Branch Before',
              code: 'BEFORE',
            ),
          ],
        ));
      });
      final database = SqliteMigrationManager.database!;
      final durableBefore = await tester.runAsync(_persistedProfile);
      const trigger = 'm02_w1_reject_settings_branch_edit';
      await database.customStatement('''
        CREATE TRIGGER $trigger
        BEFORE INSERT ON settings
        WHEN NEW.key = 'store_profile_v5'
        BEGIN
          SELECT RAISE(ABORT, 'injected Settings branch edit failure');
        END
      ''');

      try {
        await tester.pumpWidget(_settings(store));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Branches & Warehouses'));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Edit'));
        await tester.pumpAndSettle();
        final fields = find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(TextField),
        );
        await tester.enterText(fields.at(0), 'Branch After');
        await tester.enterText(fields.at(1), 'AFTER');
        await tester.tap(find.widgetWithText(FilledButton, 'Save'));
        await tester.pumpAndSettle();

        final caught = tester.takeException();
        final cachedBranch = store.runtime.profile.branches.singleWhere(
          (item) => item.id == 'm02-w1-ui-edit-failure-branch',
        );
        final durableAfter = await tester.runAsync(_persistedProfile);
        expect(caught, isNotNull);
        expect(cachedBranch.name, 'Branch After');
        expect(cachedBranch.code, 'AFTER');
        expect(durableAfter, durableBefore);
      } finally {
        await database.customStatement('DROP TRIGGER IF EXISTS $trigger');
      }
    },
  );
}
