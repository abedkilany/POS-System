import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/services/account_auth_service.dart';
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
    'R18 SYS-040 mounted transport save retains both local credential stores without peer dispatch',
    (tester) async {
      m03UseWideView(tester);
      final requests = <String>[];
      final client = MockClient((request) async {
        requests.add('${request.method} ${request.url.path}');
        expect(request.method, 'GET');
        expect(request.url.path, '/api/auth/session');
        return http.Response(
          jsonEncode({
            'ok': true,
            'accountId': 'sys040-client-owner',
            'storeId': 'ST-M03AUDIT',
            'branchId': 'BR-M03AUDIT',
            'username': 'owner',
            'subscriptionStatus': 'active',
            'directSyncEnabled': true,
            'accountToken': 'sys040-access',
          }),
          200,
        );
      });
      addTearDown(client.close);
      final openedFixture = await tester.runAsync(
        () => M03Fixture.open(
          role: DeviceRole.client,
          syncMode: SyncMode.lanOnly,
        ),
      );
      final fixture = openedFixture!;
      addTearDown(fixture.close);
      await tester.runAsync(() async {
        await fixture.store.runtime.updateIdentityDuringSetup(
          fixture.store.runtime.identity.copyWith(
            hostDeviceId: 'R17-SYS040-HOST',
            deviceToken: 'sys040-unchanged-device-grant',
          ),
        );
        await AccountAuthCache.save(
          const AccountAuthCache(
            mode: 'account',
            accountId: 'sys040-client-owner',
            storeId: 'ST-M03AUDIT',
            branchId: 'BR-M03AUDIT',
            username: 'owner',
            subscriptionStatus: 'active',
            accountToken: 'sys040-access',
          ),
        );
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
      final eventRowsBefore = await fixture.database
          .customSelect('SELECT * FROM sync_events ORDER BY id')
          .get();

      await http.runWithClient(() async {
        await tester.pumpWidget(
          MaterialApp(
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
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Sync').first);
        await tester.pumpAndSettle();
        expect(requests, ['GET /api/auth/session']);
        final requestPreimage = List<String>.of(requests);
        final directSegment = find.descendant(
          of: find.byType(SegmentedButton<SyncMode>),
          matching: find.text('Direct'),
        );
        await tester.tap(directSegment);
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(FilledButton, 'Save'));
        await tester.pumpAndSettle();

        expect(requests, requestPreimage);
        await LocalDatabaseService.flushPendingWrites();
        final identityRow = await fixture.database
            .customSelect(
              'SELECT value FROM settings WHERE key = ?',
              variables: [Variable('app_identity_v1')],
            )
            .getSingle();
        final localRows = await fixture.database
            .customSelect(
              'SELECT key, value FROM local_key_values WHERE key IN (?, ?)',
              variables: [
                Variable(LanSyncSettings.storageKey),
                Variable(DirectSyncSettings.storageKey),
              ],
            )
            .get();
        final durableSettings = {
          for (final row in localRows)
            row.read<String>('key'):
                jsonDecode(row.read<String>('value')) as Map,
        };
        expect(
          durableSettings[LanSyncSettings.storageKey]?['secret'],
          'R17-W3-SYS040-lan-secret',
        );
        expect(
          durableSettings[DirectSyncSettings.storageKey]?['peerDeviceId'],
          'R17-SYS040-HOST',
        );
        expect(
          durableSettings[DirectSyncSettings.storageKey]?['apiBaseUrl'],
          'https://sync.example.test',
        );
        expect(fixture.store.runtime.identity.deviceRole, DeviceRole.client);
        expect(
          fixture.store.runtime.identity.syncMode,
          SyncMode.directConnected,
        );
        expect(
          fixture.store.runtime.identity.activeSyncTransportNormalized,
          'direct',
        );
        final identityRaw = identityRow.read<String>('value');
        final persistedIdentity = AppIdentity.fromJson(
          jsonDecode(identityRaw) as Map<String, dynamic>,
        );
        expect(persistedIdentity.deviceRole, DeviceRole.client);
        expect(persistedIdentity.hostDeviceId, 'R17-SYS040-HOST');
        expect(persistedIdentity.deviceToken, 'sys040-unchanged-device-grant');
        expect(persistedIdentity.syncMode, SyncMode.directConnected);
        expect(persistedIdentity.activeSyncTransportNormalized, 'direct');
        expect(DirectSyncSettings.load().peerDeviceId, 'R17-SYS040-HOST');
        expect(DirectSyncSettings.load().setupComplete, isTrue);
        expect(DirectSyncSettings.load().autoSyncEnabled, isTrue);
        expect(LanSyncSettings.load().autoSyncEnabled, isFalse);
        expect(LanSyncSettings.load().hostModeEnabled, isFalse);
        final eventRowsAfter = await fixture.database
            .customSelect('SELECT * FROM sync_events ORDER BY id')
            .get();
        expect(
          eventRowsAfter.map((row) => row.data).toList(),
          eventRowsBefore.map((row) => row.data).toList(),
        );
        expect(fixture.store.sync.pendingChanges, isEmpty);
        expect(fixture.store.sync.pendingQueue, isEmpty);
        await tester.pumpWidget(const SizedBox.shrink());
      }, () => client);
    },
  );
}
