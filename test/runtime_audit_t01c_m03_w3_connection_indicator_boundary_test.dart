import 'package:drift/drift.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/app.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/models/app_identity.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  testWidgets(
    'M03 connection indicator treats malformed LAN settings as disabled',
    (tester) async {
      m03UseWideView(tester);
      final fixture = (await tester.runAsync(
        () => M03Fixture.open(
          role: DeviceRole.client,
          syncMode: SyncMode.localOnly,
        ),
      ))!;
      const malformedSettings = '{m03-invalid-lan-settings';
      await LocalDatabaseService.setString(
        'lan_sync_settings_v2',
        malformedSettings,
      );
      await tester.pumpWidget(
        m03App(Scaffold(
          body: HostConnectionIndicator(store: fixture.store),
        )),
      );
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(
        tester.element(find.byType(HostConnectionIndicator)),
      );
      await tester.tap(find.byType(PopupMenuButton<void>));
      await tester.pumpAndSettle();

      expect(find.text(tr.text('connection_role_client')), findsOneWidget);
      expect(
        find.text(
          '${tr.text('connection_lan')}: ${tr.text('connection_state_disabled')}',
        ),
        findsOneWidget,
      );
      await tester.pump(const Duration(seconds: 10));
      await tester.pumpAndSettle();
      expect(
        find.text(
          '${tr.text('connection_lan')}: ${tr.text('connection_state_disabled')}',
        ),
        findsOneWidget,
      );
      final persistedSettings = await fixture.database.customSelect(
        'SELECT value FROM local_key_values WHERE key = ?',
        variables: const <Variable<Object>>[
          Variable<String>('lan_sync_settings_v2'),
        ],
      ).getSingle();
      expect(persistedSettings.read<String>('value'), malformedSettings);
    },
  );
}
