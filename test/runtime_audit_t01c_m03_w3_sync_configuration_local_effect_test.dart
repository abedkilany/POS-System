import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/services/lan_sync_service.dart';
import 'package:ventio/features/settings/settings_page.dart';
import 'package:ventio/models/app_identity.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

Future<int> _identityEventCount(M03Fixture fixture) async {
  final row = await fixture.database.customSelect(
    "SELECT COUNT(*) AS row_count FROM sync_events "
    "WHERE entity_type = 'app_identity'",
  ).getSingle();
  return row.read<int>('row_count');
}

void main() {
  testWidgets(
    'M03 Settings Host LAN save persists local configuration without a sync event',
    (tester) async {
      m03UseWideView(tester);
      final fixture = await m03OpenWidgetFixture(tester);
      addTearDown(fixture.close);
      await LanSyncSettings(
        host: '127.0.0.1',
        port: 8787,
        autoSyncEnabled: false,
        hostModeEnabled: false,
        setupComplete: false,
        mode: LanSyncDeviceMode.unconfigured,
        secret: 'M03-settings-local-effect-secret',
      ).save();
      final eventsBefore = await _identityEventCount(fixture);
      final identityBefore = fixture.store.runtime.identity;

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
      final lanTile = find.ancestor(
        of: find.text(tr.text('lan_sync')),
        matching: find.byType(ExpansionTile),
      );
      final lanSwitch =
          find.descendant(of: lanTile, matching: find.byType(Switch));
      expect(lanSwitch, findsOneWidget);
      await tester.tap(lanSwitch);
      await tester.pumpAndSettle();

      expect(fixture.store.runtime.identity.deviceRole, DeviceRole.host);
      expect(fixture.store.runtime.identity.syncMode, SyncMode.lanOnly);
      expect(
        fixture.store.runtime.identity.activeSyncTransportNormalized,
        'lan',
      );
      expect(
        await LocalDatabaseService.getString('app_identity_v1'),
        isNot(jsonEncode(identityBefore.toJson())),
      );
      final savedLan = await fixture.database.customSelect(
        'SELECT value FROM settings WHERE key = ?',
        variables: const <Variable<Object>>[
          Variable<String>(LanSyncSettings.storageKey),
        ],
      ).getSingle();
      final savedLanJson = jsonDecode(savedLan.read<String>('value'))
          as Map<String, dynamic>;
      expect(savedLanJson['setupComplete'], isTrue);
      expect(savedLanJson['hostModeEnabled'], isTrue);
      expect(await _identityEventCount(fixture), eventsBefore);
      expect(fixture.store.sync.pendingChanges, isEmpty);
      expect(fixture.store.sync.pendingQueue, isEmpty);
    },
  );
}
