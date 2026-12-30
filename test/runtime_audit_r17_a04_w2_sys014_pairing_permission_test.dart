import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/direct_sync_settings.dart';
import 'package:ventio/core/services/lan_sync_service.dart';
import 'package:ventio/features/settings/settings_page.dart';
import 'package:ventio/models/app_identity.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('restricted actor cannot enter LAN or Direct pairing from Sync Settings',
      (tester) async {
    m03UseWideView(tester);
    // Pairing controls are rendered for an unconfigured client. The shared
    // fixture defaults to a host, so open the intended role explicitly.
    final fixture = (await tester.runAsync(
      () => M03Fixture.open(role: DeviceRole.client),
    ))!;
    addTearDown(fixture.close);
    await tester.runAsync(() => fixture.store.security.applySessionUser(
          activeUser: const AppUser(
            id: 'r17-a04-w2-sync-reader',
            fullName: 'R17 Sync reader',
            username: 'r17-sync-reader',
            passwordHash: '',
            roleId: 'r17-sync-reader-role',
          ),
          currentRole: 'R17 sync reader',
          permissions: const <String>{
            AppPermission.settingsView,
            AppPermission.syncView,
          },
          rememberLogin: false,
        ));
    final identityBefore = fixture.store.runtime.identity.toJson();
    final lanBefore = LanSyncSettings.load().toJson();
    final directBefore = DirectSyncSettings.load().toJson();

    await tester.pumpWidget(m03App(SettingsPage(
      store: fixture.store,
      onLocaleChanged: (_) {},
      onThemeModeChanged: (_) {},
      themeMode: ThemeMode.light,
    )));
    await tester.pump();
    final tr = AppLocalizations.of(tester.element(find.byType(SettingsPage)));
    await tester.tap(find.text(tr.text('sync')).first);
    await tester.pump();

    expect(fixture.store.security.hasPermission(AppPermission.syncView), isTrue);
    expect(fixture.store.security.hasPermission(AppPermission.syncManage), isFalse);
    final connectButtons =
        find.widgetWithText(TextButton, tr.text('connect_to_store'));
    expect(connectButtons, findsNWidgets(2));
    for (var index = 0; index < 2; index++) {
      final button = tester.widget<TextButton>(connectButtons.at(index));
      expect(button.onPressed, isNull);
      await tester.tap(connectButtons.at(index));
      await tester.pump();
    }

    expect(fixture.store.runtime.identity.toJson(), identityBefore);
    expect(LanSyncSettings.load().toJson(), lanBefore);
    expect(DirectSyncSettings.load().toJson(), directBefore);

    // The same eligible Client route must expose the caller to an authorized
    // sync manager. Opening the dialog is the bounded UI boundary here; no
    // pairing request or remote claim is made by this witness.
    await tester.runAsync(() => fixture.store.security.applySessionUser(
          activeUser: const AppUser(
            id: 'r17-a04-w2-sync-manager',
            fullName: 'R17 Sync manager',
            username: 'r17-sync-manager',
            passwordHash: '',
            roleId: 'r17-sync-manager-role',
          ),
          currentRole: 'R17 sync manager',
          permissions: const <String>{
            AppPermission.settingsView,
            AppPermission.syncView,
            AppPermission.syncManage,
          },
          rememberLogin: false,
        ));
    await tester.pumpWidget(m03App(SettingsPage(
      store: fixture.store,
      onLocaleChanged: (_) {},
      onThemeModeChanged: (_) {},
      themeMode: ThemeMode.light,
    )));
    await tester.pump();
    expect(fixture.store.security.hasPermission(AppPermission.syncManage), isTrue);
    final authorizedConnectButtons =
        find.widgetWithText(TextButton, tr.text('connect_to_store'));
    expect(authorizedConnectButtons, findsNWidgets(2));
    for (var index = 0; index < 2; index++) {
      expect(
        tester.widget<TextButton>(authorizedConnectButtons.at(index)).onPressed,
        isNotNull,
      );
    }
    await tester.tap(authorizedConnectButtons.at(1));
    await tester.pumpAndSettle();
    expect(find.text(tr.text('connect_to_store_desc')), findsOneWidget);
    final directModeSelector = find.byWidgetPredicate(
      (widget) =>
          widget is SegmentedButton<SyncMode> &&
          widget.selected.contains(SyncMode.directConnected),
    );
    expect(directModeSelector, findsOneWidget);
    final directSelector =
        tester.widget<SegmentedButton<SyncMode>>(directModeSelector);
    expect(
      directSelector.segments.map((segment) => segment.value),
      containsAll(<SyncMode>{SyncMode.lanOnly, SyncMode.directConnected}),
    );
    expect(fixture.store.runtime.identity.toJson(), identityBefore);
    expect(LanSyncSettings.load().toJson(), lanBefore);
    expect(DirectSyncSettings.load().toJson(), directBefore);
    await tester.tap(find.text(tr.text('cancel')).last);
    await tester.pumpAndSettle();

    final connectSource = File(
      'lib/features/settings/settings_page_sync_connect_dialog.dart',
    ).readAsStringSync();
    expect(
      connectSource,
      contains('widget.store.security.requirePermission(AppPermission.syncManage)'),
    );
    expect(tester.takeException(), isNull);
  });
}
