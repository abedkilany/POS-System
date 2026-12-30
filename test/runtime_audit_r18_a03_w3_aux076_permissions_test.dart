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

const _clientId = 'aux076-late-client';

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
      'AUX-076 mounted $surface gates adoption and retries failed late write',
      (tester) async {
        m03UseWideView(tester);
        final fixture = await m03OpenWidgetFixture(tester);
        addTearDown(fixture.close);
        final hostId = fixture.store.runtime.identity.deviceId;
        final seenAt = DateTime.utc(2026, 4, 28, 12);
        var listRequests = 0;
        final client = MockClient((request) async {
          expect(request.method, 'GET');
          expect(request.url.path, '/api/sync/devices');
          listRequests++;
          return http.Response(
            jsonEncode(<String, Object?>{
              'devices': <Map<String, Object?>>[
                <String, Object?>{
                  'deviceId': _clientId,
                  'deviceName': 'AUX-076 late client',
                  'role': 'client',
                  'transport': 'direct',
                  'hostDeviceId': hostId,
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
          expect(LanSyncSettings.load().hostRegistry.containsKey(_clientId),
              isFalse);
          expect(LocalDatabaseService.getString(LanSyncSettings.storageKey),
              isNull);

          await _applyPermissions(fixture, <String>{
            AppPermission.settingsView,
            AppPermission.syncView,
            AppPermission.syncManage,
          });
          await tester.pump();
          await fixture.database.customStatement('''
            CREATE TEMP TRIGGER aux076_reject_late_registry_insert
            BEFORE INSERT ON settings
            WHEN NEW.key = 'lan_sync_settings_v2'
            BEGIN SELECT RAISE(ABORT, 'AUX-076 injected adoption write failure'); END
          ''');
          await fixture.database.customStatement('''
            CREATE TEMP TRIGGER aux076_reject_late_registry_update
            BEFORE UPDATE ON settings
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
          expect(LanSyncSettings.load().hostRegistry.containsKey(_clientId),
              isFalse);
          expect(LocalDatabaseService.getString(LanSyncSettings.storageKey),
              isNull);
          expect(await _rows(fixture, 'settings'), isEmpty);
          expect(await _rows(fixture, 'local_key_values'), isEmpty);

          await fixture.database.customStatement(
              'DROP TRIGGER aux076_reject_late_registry_insert');
          await fixture.database.customStatement(
              'DROP TRIGGER aux076_reject_late_registry_update');
          await tester.tap(refresh.first);
          await tester.pump(const Duration(milliseconds: 100));
          await tester.pump(const Duration(milliseconds: 100));
          expect(find.text('Device registry update failed. Refresh to retry.'),
              findsNothing);
          final adopted = LanSyncSettings.load().hostRegistry[_clientId];
          expect(adopted, isNotNull);
          expect(adopted!.hostDeviceId, hostId);
          expect(adopted.deviceName, 'AUX-076 late client');
          expect(adopted.lastSeenAt, seenAt);
          expect(await _rows(fixture, 'settings'), hasLength(1));
          expect(await _rows(fixture, 'local_key_values'), hasLength(1));
        });
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }
}
