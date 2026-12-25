import 'package:flutter/material.dart';
import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/lan_sync_service.dart';
import 'package:ventio/features/settings/settings_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  testWidgets(
    'M03 Host sync monitoring renders its active LAN registry device',
    (tester) async {
      m03UseWideView(tester);
      final fixture = await m03OpenWidgetFixture(tester);
      const clientId = 'm03-monitoring-registry-client-75';
      await LanSyncSettings(
        host: '127.0.0.1',
        port: 8787,
        autoSyncEnabled: false,
        hostModeEnabled: true,
        setupComplete: true,
        mode: LanSyncDeviceMode.host,
        secret: 'm03-monitoring-registry-secret',
        hostRegistry: <String, HostRegistryDevice>{
          clientId: HostRegistryDevice(
            clientDeviceId: clientId,
            hostDeviceId: fixture.store.sync.deviceId,
            deviceToken: 'm03-monitoring-registry-token',
            deviceName: 'M03 registered monitoring client',
            pairedAt: DateTime.utc(2026, 8, 4),
          ),
        },
      ).save();
      final registryBefore = await fixture.database.customSelect(
        'SELECT value FROM settings WHERE key = ?',
        variables: <Variable<Object>>[
          const Variable<String>(LanSyncSettings.storageKey),
        ],
      ).getSingle();

      await tester.pumpWidget(
        m03App(SettingsPage(
          onLocaleChanged: (_) {},
          onThemeModeChanged: (_) {},
          themeMode: ThemeMode.light,
          store: fixture.store,
        )),
      );
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(tester.element(find.byType(SettingsPage)));
      await tester.tap(find.text(tr.text('sync')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(tr.text('sync_monitoring_diagnostics')));
      await tester.pumpAndSettle();

      expect(find.text('M03 registered monitoring client'), findsOneWidget);
      expect(find.text(tr.text('delete')), findsOneWidget);
      expect(find.text(tr.text('suspend')), findsOneWidget);
      final registryAfter = await fixture.database.customSelect(
        'SELECT value FROM settings WHERE key = ?',
        variables: <Variable<Object>>[
          const Variable<String>(LanSyncSettings.storageKey),
        ],
      ).getSingle();
      expect(registryAfter.read<String>('value'),
          registryBefore.read<String>('value'));
    },
  );

  testWidgets(
    'M03 Host sync monitoring omits revoked registry devices',
    (tester) async {
      m03UseWideView(tester);
      final fixture = await m03OpenWidgetFixture(tester);
      const activeId = 'm03-monitoring-active-client-75';
      const revokedId = 'm03-monitoring-revoked-client-75';
      await LanSyncSettings(
        host: '127.0.0.1',
        port: 8787,
        autoSyncEnabled: false,
        hostModeEnabled: true,
        setupComplete: true,
        mode: LanSyncDeviceMode.host,
        secret: 'm03-monitoring-revoked-boundary',
        hostRegistry: <String, HostRegistryDevice>{
          activeId: HostRegistryDevice(
            clientDeviceId: activeId,
            hostDeviceId: fixture.store.sync.deviceId,
            deviceToken: 'm03-monitoring-active-token',
            deviceName: 'M03 active registry client',
            pairedAt: DateTime.utc(2026, 8, 4),
          ),
          revokedId: const HostRegistryDevice(
            clientDeviceId: revokedId,
            hostDeviceId: 'm03-monitoring-host',
            deviceToken: 'm03-monitoring-revoked-token',
            deviceName: 'M03 revoked registry client',
            status: 'revoked',
          ),
        },
      ).save();

      await tester.pumpWidget(
        m03App(SettingsPage(
          onLocaleChanged: (_) {},
          onThemeModeChanged: (_) {},
          themeMode: ThemeMode.light,
          store: fixture.store,
        )),
      );
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(tester.element(find.byType(SettingsPage)));
      await tester.tap(find.text(tr.text('sync')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(tr.text('sync_monitoring_diagnostics')));
      await tester.pumpAndSettle();

      expect(find.text('M03 active registry client'), findsOneWidget);
      expect(find.text('M03 revoked registry client'), findsNothing);
    },
  );

  testWidgets(
    'M03 sync-view actor cannot delete a registered device without syncManage',
    (tester) async {
      m03UseWideView(tester);
      final fixture = await m03OpenWidgetFixture(tester);
      const clientId = 'm03-monitoring-restricted-client-75';
      await LanSyncSettings(
        host: '127.0.0.1',
        port: 8787,
        autoSyncEnabled: false,
        hostModeEnabled: true,
        setupComplete: true,
        mode: LanSyncDeviceMode.host,
        secret: 'm03-monitoring-permissions',
        hostRegistry: <String, HostRegistryDevice>{
          clientId: HostRegistryDevice(
            clientDeviceId: clientId,
            hostDeviceId: fixture.store.sync.deviceId,
            deviceToken: 'm03-monitoring-restricted-token',
            deviceName: 'M03 restricted monitoring client',
            pairedAt: DateTime.utc(2026, 8, 4),
          ),
        },
      ).save();
      await fixture.store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm03-sync-monitoring-viewer',
          fullName: 'M03 sync monitoring viewer',
          username: 'm03-sync-monitoring-viewer',
          passwordHash: '',
          roleId: 'm03-sync-monitoring-viewer',
        ),
        currentRole: 'm03-sync-monitoring-viewer',
        permissions: const <String>{
          AppPermission.settingsView,
          AppPermission.syncView,
        },
        rememberLogin: false,
      );

      await tester.pumpWidget(
        m03App(SettingsPage(
          onLocaleChanged: (_) {},
          onThemeModeChanged: (_) {},
          themeMode: ThemeMode.light,
          store: fixture.store,
        )),
      );
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(tester.element(find.byType(SettingsPage)));
      await tester.tap(find.text(tr.text('sync')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(tr.text('sync_monitoring_diagnostics')));
      await tester.pumpAndSettle();
      expect(find.text('M03 restricted monitoring client'), findsOneWidget);

      await tester.tap(find.widgetWithText(TextButton, tr.text('delete')));
      await tester.pump();
      expect(tester.takeException(), isA<StateError>());
      expect(find.text(tr.text('delete_sync_device')), findsNothing);
      expect(LanSyncSettings.load().hostRegistry.containsKey(clientId), isTrue);
      expect(fixture.store.security.hasPermission(AppPermission.syncManage),
          isFalse);
    },
  );
}
