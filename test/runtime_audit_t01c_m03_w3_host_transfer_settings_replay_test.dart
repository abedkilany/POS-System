import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/lan_sync_service.dart';
import 'package:ventio/features/settings/settings_page.dart';
import 'package:ventio/models/app_identity.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  testWidgets(
    'M03 replaying the Settings Host-transfer request creates two local commands',
    (tester) async {
      m03UseWideView(tester);
      final fixture = await m03OpenWidgetFixture(
        tester,
        role: DeviceRole.client,
        syncMode: SyncMode.lanOnly,
      );
      await LanSyncSettings(
        host: '127.0.0.1',
        port: 8787,
        autoSyncEnabled: false,
        hostModeEnabled: false,
        setupComplete: true,
        mode: LanSyncDeviceMode.client,
        secret: 'm03-settings-transfer-replay',
      ).save();

      await tester.pumpWidget(m03App(SettingsPage(
        store: fixture.store,
        onLocaleChanged: (_) {},
        onThemeModeChanged: (_) {},
        themeMode: ThemeMode.light,
      )));
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(tester.element(find.byType(SettingsPage)));
      await tester.tap(find.text(tr.text('sync')).first);
      await tester.pumpAndSettle();
      final request = find.text(tr.text('request_to_become_host'));
      expect(request, findsOneWidget);

      await tester.tap(request);
      await tester.pumpAndSettle();
      await tester.tap(request);
      await tester.pumpAndSettle();

      final transferChanges = fixture.store.sync.pendingChanges
          .where((change) =>
              change.entityType == 'host_transfer' &&
              change.operation == 'request')
          .toList(growable: false);
      expect(transferChanges, hasLength(2));
      expect(transferChanges.map((change) => change.id).toSet(), hasLength(2));
      expect(
        transferChanges.every((change) =>
            change.payload['reason'] ==
            tr.text('user_requested_host_role_reason')),
        isTrue,
      );
      expect(
        fixture.store.sync.pendingQueue
            .where((item) =>
                transferChanges.any((change) => change.id == item.changeId))
            .length,
        2,
      );
    },
  );
}
