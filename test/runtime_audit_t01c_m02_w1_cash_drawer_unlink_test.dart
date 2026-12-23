import 'dart:async';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/settings/settings_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Future<void> _applyActor(AppStore store, Set<String> permissions, String id) =>
    store.security.applySessionUser(
      activeUser: AppUser(
        id: id,
        fullName: id,
        username: id,
        passwordHash: '',
        roleId: id,
        extraPermissions: permissions,
      ),
      currentRole: id,
      permissions: permissions,
      rememberLogin: false,
    );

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

Future<void> _openDeviceSettings(WidgetTester tester, AppStore store) async {
  await tester.pumpWidget(_settings(store));
  await tester.runAsync(() async {
    await AccountingService.listActiveCashLocations(includeBank: false);
  });
  await tester.pumpAndSettle();
  await tester.tap(find.text('Devices'));
  await tester.runAsync(() async {
    await AccountingService.listActiveCashLocations(includeBank: false);
  });
  await tester.pumpAndSettle();
}

void main() {
  tearDown(() async {
    AccountingService.setMutationListener(null);
    await support.shutdownPhase5SqliteStoreForTesting();
  });

  testWidgets('M02-W1 Settings unlink clears the linked drawer assignment', (tester) async {
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final store = (await tester.runAsync(support.readyPhase5SqliteStore))!;
    final db = SqliteMigrationManager.database!;
    late String drawerId;
    final deviceId = store.sync.deviceId.trim();
    expect(deviceId, isNotEmpty);
    const branchId = 'm02-w1-unlink-branch';
    await tester.runAsync(() async {
      await AccountingService.createCashLocation(
        name: 'M02 W1 terminal drawer',
        type: 'cash_drawer',
        code: 'M02-W1-TERMINAL-DRAWER',
      );
      final drawerRow = await db.customSelect(
        "SELECT id FROM cash_locations WHERE code = 'M02-W1-TERMINAL-DRAWER' AND deleted_at = ''",
      ).getSingle();
      drawerId = drawerRow.read<String>('id');
      await AccountingService.linkCashDrawerToDevice(
        cashLocationId: drawerId,
        deviceId: deviceId,
        branchId: branchId,
      );
      final linkedBefore = await db.customSelect(
        'SELECT device_id, branch_id FROM cash_locations WHERE id = ?',
        variables: [Variable<String>(drawerId)],
      ).getSingle();
      expect(linkedBefore.read<String>('device_id'), deviceId);
      expect(linkedBefore.read<String>('branch_id'), branchId);
    });

    await tester.runAsync(() async {
      await _applyActor(store, const {AppPermission.settingsView}, 'm02-w1-drawer-viewer');
    });
    await _openDeviceSettings(tester, store);
    final unlinkButton = find.widgetWithText(OutlinedButton, 'Unlink drawer');
    expect(unlinkButton, findsOneWidget);
    expect(tester.widget<OutlinedButton>(unlinkButton).onPressed, isNull);
    await tester.runAsync(() async {
      final deniedState = await db.customSelect(
        'SELECT device_id, branch_id FROM cash_locations WHERE id = ?',
        variables: [Variable<String>(drawerId)],
      ).getSingle();
      expect(deniedState.read<String>('device_id'), deviceId);
      expect(deniedState.read<String>('branch_id'), branchId);
    });

    await tester.runAsync(() async {
      await _applyActor(
        store,
        const {AppPermission.settingsView, AppPermission.cashBoxManage},
        'm02-w1-drawer-manager',
      );
    });
    await _openDeviceSettings(tester, store);
    final enabledUnlink = find.widgetWithText(OutlinedButton, 'Unlink drawer');
    expect(tester.widget<OutlinedButton>(enabledUnlink).onPressed, isNotNull);
    await tester.ensureVisible(enabledUnlink);
    final unlinkCommitted = Completer<void>();
    AccountingService.setMutationListener(() {
      if (!unlinkCommitted.isCompleted) unlinkCommitted.complete();
    });
    await tester.runAsync(() async {
      await tester.tap(enabledUnlink);
      await unlinkCommitted.future.timeout(const Duration(seconds: 5));
    });
    await tester.pumpAndSettle();

    await tester.runAsync(() async {
      final persisted = await db.customSelect(
        'SELECT device_id, branch_id FROM cash_locations WHERE id = ?',
        variables: [Variable<String>(drawerId)],
      ).getSingle();
      expect(persisted.read<String>('device_id'), isEmpty);
      expect(persisted.read<String>('branch_id'), branchId);
    });
  });
}
