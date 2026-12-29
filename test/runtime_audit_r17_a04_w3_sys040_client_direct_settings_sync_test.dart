import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/direct_sync_settings.dart';
import 'package:ventio/core/services/lan_sync_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/features/settings/settings_page.dart';
import 'package:ventio/models/app_identity.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'R17-A04-W3-11 SYS-040 Settings saves configured Client Direct transport locally',
    (tester) async {
      final openedFixture = await tester.runAsync(
        () => M03Fixture.open(
          role: DeviceRole.client,
          syncMode: SyncMode.lanOnly,
        ),
      );
      final fixture = openedFixture!;
      addTearDown(fixture.close);
      await tester.runAsync(() async {
        await LanSyncSettings(
          host: '127.0.0.1',
          port: 8787,
          autoSyncEnabled: true,
          hostModeEnabled: false,
          setupComplete: true,
          mode: LanSyncDeviceMode.client,
          secret: 'R17-W3-SYS040-lan-secret',
        ).save();
        await DirectSyncSettings(
          apiBaseUrl: 'https://sync.example.test',
          peerDeviceId: 'R17-SYS040-HOST',
          setupComplete: true,
          autoSyncEnabled: false,
        ).save();
      });
      final eventRowsBefore = await fixture.database.customSelect(
        'SELECT * FROM sync_events ORDER BY id',
      ).get();

      await tester.pumpWidget(MaterialApp(
        localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const <Locale>[Locale('en')],
        home: SettingsPage(
          onLocaleChanged: (_) {},
          onThemeModeChanged: (_) {},
          themeMode: ThemeMode.light,
          store: fixture.store,
        ),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sync').first);
      await tester.pumpAndSettle();
      final directSegment = find.descendant(
        of: find.byType(SegmentedButton<SyncMode>),
        matching: find.text('Direct'),
      );
      await tester.tap(directSegment);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();

      expect(fixture.store.runtime.identity.deviceRole, DeviceRole.client);
      expect(fixture.store.runtime.identity.syncMode, SyncMode.directConnected);
      expect(fixture.store.runtime.identity.activeSyncTransportNormalized, 'direct');
      final identityRaw = LocalDatabaseService.getString('app_identity_v1');
      final persistedIdentity = AppIdentity.fromJson(
        jsonDecode(identityRaw!) as Map<String, dynamic>,
      );
      expect(persistedIdentity.deviceRole, DeviceRole.client);
      expect(persistedIdentity.syncMode, SyncMode.directConnected);
      expect(persistedIdentity.activeSyncTransportNormalized, 'direct');
      expect(DirectSyncSettings.load().peerDeviceId, 'R17-SYS040-HOST');
      expect(DirectSyncSettings.load().setupComplete, isTrue);
      expect(DirectSyncSettings.load().autoSyncEnabled, isTrue);
      expect(LanSyncSettings.load().autoSyncEnabled, isFalse);
      expect(LanSyncSettings.load().hostModeEnabled, isFalse);
      final eventRowsAfter = await fixture.database.customSelect(
        'SELECT * FROM sync_events ORDER BY id',
      ).get();
      expect(eventRowsAfter.map((row) => row.data).toList(),
          eventRowsBefore.map((row) => row.data).toList());
      expect(fixture.store.sync.pendingChanges, isEmpty);
      expect(fixture.store.sync.pendingQueue, isEmpty);
    },
  );
}
