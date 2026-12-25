import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/lan_sync_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/features/settings/settings_page.dart';
import 'package:ventio/models/app_identity.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'rejected LAN pairing leaves the client identity and saved transport settings unchanged',
    (tester) async {
      final fixture = await M03Fixture.open(
        role: DeviceRole.client,
        syncMode: SyncMode.lanOnly,
      );
      addTearDown(fixture.close);
      await fixture.store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm03-w1-lan-pair-failure-manager',
          fullName: 'M03 LAN pairing failure manager',
          username: 'm03-lan-pair-failure-manager',
          passwordHash: '',
          roleId: 'm03-w1-lan-pair-failure-manager',
        ),
        currentRole: 'm03-w1-lan-pair-failure-manager',
        permissions: const <String>{
          AppPermission.settingsView,
          AppPermission.syncView,
          AppPermission.syncManage,
        },
        rememberLogin: false,
      );
      final identityBefore = fixture.store.runtime.identity.toJson();
      final persistedBefore = LocalDatabaseService.getString('app_identity_v1');
      final lanBefore = LanSyncSettings.load().toJson();
      final requests = <String>[];
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((request) async {
        requests.add(request.uri.path);
        request.response.statusCode = HttpStatus.forbidden;
        request.response.write('pairing code expired');
        await request.response.close();
      });

      m03UseWideView(tester);
      await tester.pumpWidget(m03App(SettingsPage(
        store: fixture.store,
        onLocaleChanged: (_) {},
        onThemeModeChanged: (_) {},
        themeMode: ThemeMode.light,
      )));
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(tester.element(find.byType(SettingsPage)));
      await tester.tap(find.text(tr.text('sync')));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ExpansionTile, tr.text('lan_sync')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(OutlinedButton, tr.text('connect_to_store')),
      );
      await tester.pumpAndSettle();

      final dialog = find.byType(AlertDialog);
      final fields = find.descendant(of: dialog, matching: find.byType(TextField));
      await tester.enterText(fields.at(0), '127.0.0.1');
      await tester.enterText(fields.at(1), server.port.toString());
      await tester.enterText(fields.at(2), 'expired-m03-pairing-code');
      await tester.tap(find.widgetWithText(FilledButton, tr.text('save')));
      await tester.pumpAndSettle();

      expect(requests, <String>['/pairing/claim']);
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(fixture.store.runtime.identity.toJson(), identityBefore);
      expect(LocalDatabaseService.getString('app_identity_v1'), persistedBefore);
      expect(LanSyncSettings.load().toJson(), lanBefore);
    },
  );
}
