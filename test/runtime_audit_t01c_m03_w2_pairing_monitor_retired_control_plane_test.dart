import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/direct_sync_settings.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/features/settings/settings_page.dart';
import 'package:ventio/models/app_identity.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  testWidgets(
    'AUX-077.cross_module Direct pairing monitor cannot adopt a Host Registry device',
    (tester) async {
      m03UseWideView(tester);
      final fixture = (await tester.runAsync(
        () => M03Fixture.open(role: DeviceRole.host),
      ))!;
      addTearDown(fixture.close);
      await LocalDatabaseService.setString(
        'direct_pairing_code_v1',
        'M03-MONITOR-CODE',
      );
      await LocalDatabaseService.setString(
        'direct_pairing_expires_at_v1',
        DateTime.now().add(const Duration(minutes: 2)).toIso8601String(),
      );
      expect(fixture.store.runtime.identity.isHost, isTrue);
      expect(LanSyncSettings.load().hostRegistry, isEmpty);

      await tester.pumpWidget(
        m03App(SettingsPage(
          store: fixture.store,
          onLocaleChanged: (_) {},
          onThemeModeChanged: (_) {},
          themeMode: ThemeMode.light,
        )),
      );
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(tester.element(find.byType(SettingsPage)));
      await tester.tap(find.text(tr.text('sync')));
      await tester.pumpAndSettle();

      // The pairing monitor's default control-plane client is retired; the
      // consumed-status response cannot cross into the local Host Registry.
      await tester.pump(const Duration(seconds: 1));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 25)),
      );
      await tester.pump();

      expect(LanSyncSettings.load().hostRegistry, isEmpty);
      expect(
        LocalDatabaseService.getString('direct_pairing_code_v1'),
        'M03-MONITOR-CODE',
      );
    },
  );
}
