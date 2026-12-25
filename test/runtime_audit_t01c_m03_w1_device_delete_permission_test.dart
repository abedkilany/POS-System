import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/lan_sync_service.dart';
import 'package:ventio/core/sync_unified/sync_device_state.dart';
import 'package:ventio/features/settings/settings_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'sync viewer cannot permanently delete a host registry device without sync-manage permission',
    (tester) async {
      final fixture = await m03OpenWidgetFixture(tester);
      final lanBefore = LanSyncSettings.load().copyWith(
        hostModeEnabled: true,
        setupComplete: true,
        mode: LanSyncDeviceMode.host,
        hostRegistry: const <String, HostRegistryDevice>{
          'm03-w1-restricted-delete-peer': HostRegistryDevice(
            clientDeviceId: 'm03-w1-restricted-delete-peer',
            deviceToken: 'm03-w1-peer-token',
            deviceName: 'M03 delete permission peer',
          ),
        },
      );
      await lanBefore.save();
      await SyncDeviceAccessStore.markWipePending(
        'm03-w1-restricted-delete-peer',
        deviceToken: 'm03-w1-peer-token',
      );
      await fixture.store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm03-w1-sync-viewer',
          fullName: 'M03 sync viewer',
          username: 'm03-sync-viewer',
          passwordHash: '',
          roleId: 'm03-w1-sync-viewer',
        ),
        currentRole: 'm03-w1-sync-viewer',
        permissions: const <String>{
          AppPermission.settingsView,
          AppPermission.syncView,
        },
        rememberLogin: false,
      );
      final registryBefore = LanSyncSettings.load().toJson();
      final pendingBefore = SyncDeviceAccessStore.wipePendingDeviceIds();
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
      await tester.tap(find.text(tr.text('sync_monitoring_diagnostics')));
      await tester.pumpAndSettle();

      final deleteButton =
          find.widgetWithText(OutlinedButton, tr.text('permanent_delete'));
      expect(deleteButton, findsOneWidget);
      await tester.tap(deleteButton);
      await tester.pumpAndSettle();

      expect(tester.takeException().toString(),
          contains('You do not have permission: sync.manage'));
      expect(LanSyncSettings.load().toJson(), registryBefore);
      expect(SyncDeviceAccessStore.wipePendingDeviceIds(), pendingBefore);
    },
  );
}
