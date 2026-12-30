import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/account_auth_service.dart';
import 'package:ventio/core/services/direct_control_plane_service.dart';
import 'package:ventio/core/services/lan_sync_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/features/account/store_account_dashboard_page.dart';
import 'package:ventio/features/shared/sync_monitoring_section.dart';
import 'package:ventio/features/settings/settings_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

const _clientId = 'aux076-existing-client';
const _revokedId = 'aux076-revoked-client';
const _foreignId = 'aux076-other-host-client';

Future<void> _applyPermissions(M03Fixture fixture, Set<String> permissions) =>
    fixture.store.security.applySessionUser(
      activeUser: AppUser(
        id: 'aux076-monitoring-actor',
        fullName: 'AUX-076 monitoring actor',
        username: 'aux076-monitoring-actor',
        passwordHash: '',
        roleId: 'aux076-monitoring-actor',
        extraPermissions: permissions,
      ),
      currentRole: 'aux076-monitoring-actor',
      permissions: permissions,
      rememberLogin: false,
    );

Future<List<Map<String, Object?>>> _rows(M03Fixture fixture, String table) async =>
    (await fixture.database.customSelect(
      'SELECT * FROM $table WHERE key = ?',
      variables: const <Variable<Object>>[
        Variable<String>(LanSyncSettings.storageKey),
      ],
    ).get())
        .map((row) => row.data)
        .toList(growable: false);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final surface in <String>['Settings', 'Account Dashboard']) {
    testWidgets(
      'AUX-076 mounted $surface refresh requires manage permission and preserves preimage on failed write',
      (tester) async {
        m03UseWideView(tester);
        final fixture = await m03OpenWidgetFixture(tester);
        addTearDown(fixture.close);
        final hostId = fixture.store.runtime.identity.deviceId;
        final seenAt = DateTime.utc(2026, 4, 28, 12);
        final beforeSeenAt = DateTime.utc(2026, 4, 27, 12);
        final initial = LanSyncSettings(
          host: '127.0.0.1', port: 8700,
          autoSyncEnabled: false, hostModeEnabled: true,
          setupComplete: true, mode: LanSyncDeviceMode.host,
          hostRegistry: <String, HostRegistryDevice>{
            _clientId: HostRegistryDevice(
              clientDeviceId: _clientId, deviceToken: 'fixture-client-token',
              hostDeviceId: hostId, deviceName: 'Original name',
              source: 'manual', pairedAt: beforeSeenAt, lastSeenAt: beforeSeenAt,
            ),
            _revokedId: HostRegistryDevice(
              clientDeviceId: _revokedId, deviceToken: '',
              hostDeviceId: hostId, deviceName: 'Revoked original',
              status: 'revoked', lastSeenAt: beforeSeenAt,
            ),
            _foreignId: HostRegistryDevice(
              clientDeviceId: _foreignId, deviceToken: '',
              hostDeviceId: 'other-host', deviceName: 'Foreign original',
              lastSeenAt: beforeSeenAt,
            ),
          },
        );
        await initial.save();
        final before = LocalDatabaseService.getString(LanSyncSettings.storageKey);
        final beforeSettings = await _rows(fixture, 'settings');
        final beforeMirror = await _rows(fixture, 'local_key_values');
        expect(before, isNotNull);
        expect(beforeSettings, hasLength(1));
        expect(beforeMirror, hasLength(1));
        var listRequests = 0;
        var rejectList = false;
        final client = MockClient((request) async {
          if (request.method != 'GET' || request.url.path != '/api/sync/devices') {
            return http.Response('{}', 404);
          }
          expect(request.url.queryParameters['store_id'], 'ST-M03AUDIT');
          expect(request.url.queryParameters['branch_id'], 'BR-M03AUDIT');
          listRequests++;
          if (rejectList) {
            return http.Response(jsonEncode({'ok': false, 'error': 'fixture'}), 200);
          }
          return http.Response(
            jsonEncode(<String, Object?>{
              'ok': true,
              'devices': <Map<String, Object?>>[
                <String, Object?>{
                  'deviceId': _clientId,
                  'deviceName': 'AUX-076 updated client',
                  'role': 'client',
                  'transport': 'direct',
                  'hostDeviceId': hostId,
                  'lastSeenAt': seenAt.toIso8601String(),
                },
                for (final id in [_revokedId, _foreignId])
                  <String, Object?>{
                    'deviceId': id,
                    'deviceName': 'Must not overwrite $id',
                    'role': 'client', 'transport': 'direct',
                    'hostDeviceId': id == _foreignId ? 'other-host' : hostId,
                    'lastSeenAt': seenAt.toIso8601String(),
                  },
              ],
            }),
            200,
          );
        });
        addTearDown(client.close);
        await const VpsControlPlaneSettings(
          enabled: true,
          apiBaseUrl: 'https://aux076-monitor.invalid',
        ).save();

        Widget surfaceWidget() {
          if (surface == 'Settings') {
            return SettingsPage(
              store: fixture.store,
              themeMode: ThemeMode.light,
              onLocaleChanged: (_) {},
              onThemeModeChanged: (_) {},
            );
          }
          return StoreAccountDashboardPage(
            store: fixture.store,
            cache: const AccountAuthCache(
              mode: 'account',
              accountId: 'aux076-account',
              storeId: 'ST-M03AUDIT',
              branchId: 'BR-M03AUDIT',
              subscriptionStatus: 'active',
            ),
            hasStoreIdentity: true,
            hasLocalStoreData: true,
            canRecoverStoreData: false,
            onRecoverStoreIdentity: () {},
            onRecoverStoreData: () async {},
            onLogout: () async {},
            onLocaleChanged: (_) {},
          );
        }

        await _applyPermissions(fixture, <String>{
          AppPermission.settingsView,
          AppPermission.syncView,
        });
        await http.runWithClient(() async {
          await tester.pumpWidget(m03App(surfaceWidget()));
          await tester.pump(const Duration(milliseconds: 100));
          final tr = AppLocalizations.of(
            tester.element(find.byType(surface == 'Settings'
                ? SettingsPage
                : StoreAccountDashboardPage)),
          );
          if (surface == 'Settings') {
            await tester.tap(find.text(tr.text('sync')).first);
            await tester.pump(const Duration(milliseconds: 100));
          }
          final monitoring = find.text(tr.text('sync_monitoring_diagnostics'));
          await tester.ensureVisible(monitoring);
          await tester.tap(monitoring);
          await tester.pump(const Duration(milliseconds: 100));
          await tester.pump(const Duration(milliseconds: 100));

          expect(listRequests, greaterThan(0));
          expect(fixture.store.security.hasPermission(AppPermission.syncManage),
              isFalse);
          expect(LocalDatabaseService.getString(LanSyncSettings.storageKey), before);
          expect(await _rows(fixture, 'settings'), beforeSettings);
          expect(await _rows(fixture, 'local_key_values'), beforeMirror);

          await _applyPermissions(fixture, <String>{
            AppPermission.settingsView,
            AppPermission.syncView,
            AppPermission.syncManage,
          });
          await tester.pump();
          await fixture.database.customStatement('''
            CREATE TEMP TRIGGER aux076_reject_late_registry_insert
            BEFORE INSERT ON local_key_values
            WHEN NEW.key = 'lan_sync_settings_v2'
            BEGIN SELECT RAISE(ABORT, 'AUX-076 injected adoption write failure'); END
          ''');
          await fixture.database.customStatement('''
            CREATE TEMP TRIGGER aux076_reject_late_registry_update
            BEFORE UPDATE ON local_key_values
            WHEN NEW.key = 'lan_sync_settings_v2'
            BEGIN SELECT RAISE(ABORT, 'AUX-076 injected adoption write failure'); END
          ''');

          final refresh = find.descendant(
            of: find.byType(SyncMonitoringSection),
            matching: find.byTooltip(tr.text('refresh')),
          );
          expect(refresh, findsWidgets);
          await tester.ensureVisible(refresh.first);
          await tester.tap(refresh.first);
          await tester.pump(const Duration(milliseconds: 100));
          await tester.pump(const Duration(milliseconds: 100));
          expect(find.text('Device registry update failed. Refresh to retry.'),
              findsOneWidget);
          expect(LocalDatabaseService.getString(LanSyncSettings.storageKey), before);
          expect(await _rows(fixture, 'settings'), beforeSettings);
          expect(await _rows(fixture, 'local_key_values'), beforeMirror);

          await fixture.database.customStatement(
              'DROP TRIGGER aux076_reject_late_registry_insert');
          await fixture.database.customStatement(
              'DROP TRIGGER aux076_reject_late_registry_update');
          // A provider error envelope with HTTP 200 must not trigger adoption.
          rejectList = true;
          await tester.tap(refresh.first);
          await tester.pump(const Duration(milliseconds: 100));
          await tester.pump(const Duration(milliseconds: 100));
          expect(LocalDatabaseService.getString(LanSyncSettings.storageKey), before);
          expect(await _rows(fixture, 'settings'), beforeSettings);
          expect(await _rows(fixture, 'local_key_values'), beforeMirror);
          rejectList = false;
          await tester.tap(refresh.first);
          await tester.pump(const Duration(milliseconds: 100));
          await tester.pump(const Duration(milliseconds: 100));
          expect(find.text('Device registry update failed. Refresh to retry.'),
              findsNothing);
          final adopted = LanSyncSettings.load().hostRegistry[_clientId];
          expect(adopted, isNotNull);
          expect(adopted!.hostDeviceId, hostId);
          expect(adopted.deviceName, 'AUX-076 updated client');
          expect(adopted.lastSeenAt, seenAt);
          final expected = initial.copyWith(hostRegistry: {
            ...initial.hostRegistry,
            _clientId: initial.hostRegistry[_clientId]!.copyWith(
              deviceName: 'AUX-076 updated client', lastSeenAt: seenAt,
            ),
          });
          expect(LanSyncSettings.load().toJson(), expected.toJson());
          final persisted = LocalDatabaseService.getString(LanSyncSettings.storageKey);
          expect(jsonDecode(persisted!), expected.toJson());
          expect((await _rows(fixture, 'settings')).single['value'], persisted);
          expect((await _rows(fixture, 'local_key_values')).single['value'], persisted);
        });
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }
}
