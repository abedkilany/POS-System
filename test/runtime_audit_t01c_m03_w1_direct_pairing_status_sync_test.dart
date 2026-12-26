import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/direct_control_plane_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/services/lan_sync_service.dart';
import 'package:ventio/features/settings/settings_page.dart';
import 'package:ventio/models/app_identity.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'Direct pairing status poll adopts the consumed client into Host registry',
    (tester) async {
      final fixture = await m03OpenWidgetFixture(tester);
      final hostDeviceId = fixture.store.sync.deviceId;
      await fixture.store.runtime.updateIdentityDuringSetup(
        fixture.store.runtime.identity.copyWith(
          syncMode: SyncMode.directConnected,
        ),
      );
      const pairingCode = 'M03PAIRINGSTATUS42';
      const claimedClientId = 'm03-w1-status-claimed-client';
      const claimedClientName = 'M03 status claimed client';
      const claimedDeviceToken = 'm03-w1-status-claimed-token';
      final claimedAt = DateTime.utc(2037, 4, 5, 6, 7, 8);
      await LocalDatabaseService.setString(
        'account_auth_cache_v1',
        '{"accountToken":"m03-w1-status-account-token","refreshToken":"m03-w1-status-refresh-token"}',
      );
      await LocalDatabaseService.setString(
        'direct_pairing_code_v1',
        pairingCode,
      );
      await LocalDatabaseService.setString(
        'direct_pairing_expires_at_v1',
        DateTime.now().add(const Duration(minutes: 4)).toIso8601String(),
      );
      await VpsControlPlaneSettings(
        enabled: true,
        apiBaseUrl: 'https://m03-w1-pairing-status.example',
      ).save();

      final statusRequests = <http.Request>[];
      final client = MockClient((request) async {
        if (request.url.path == '/api/auth/session') {
          return http.Response(
            '{"ok":true,"accountToken":"m03-w1-refreshed-token","refreshToken":"m03-w1-next-refresh","directSyncEnabled":true}',
            200,
            headers: const <String, String>{
              'content-type': 'application/json',
            },
          );
        }
        if (request.url.path == '/api/sync/pairing/status') {
          statusRequests.add(request);
          return http.Response(
            jsonEncode(<String, Object?>{
              'ok': true,
              'status': 'consumed',
              'claimedAt': claimedAt.toIso8601String(),
              'claimedByDeviceId': claimedClientId,
              'claimedByDeviceName': claimedClientName,
              'claimedDeviceToken': claimedDeviceToken,
            }),
            200,
            headers: const <String, String>{
              'content-type': 'application/json',
            },
          );
        }
        return http.Response('unexpected route ${request.url.path}', 404);
      });

      m03UseWideView(tester);
      await http.runWithClient(() async {
        await tester.pumpWidget(m03App(SettingsPage(
          store: fixture.store,
          onLocaleChanged: (_) {},
          onThemeModeChanged: (_) {},
          themeMode: ThemeMode.light,
        )));
        await tester.pumpAndSettle();
        final tr = AppLocalizations.of(
          tester.element(find.byType(SettingsPage)),
        );
        await tester.tap(find.text(tr.text('sync')));
        await tester.pumpAndSettle();
        final showCode = find.widgetWithText(
          OutlinedButton,
          tr.text('show_code'),
        );
        await tester.tap(showCode);
        await tester.pump();

        await tester.pump(const Duration(seconds: 1));
        await tester.pump();
        expect(statusRequests, hasLength(1));
        final statusRequest = statusRequests.single;
        expect(statusRequest.method, 'POST');
        expect(jsonDecode(statusRequest.body), <String, Object?>{
          'storeId': fixture.store.runtime.identity.storeId,
          'branchId': fixture.store.runtime.identity.branchId,
          'code': pairingCode,
        });

        final registry = LanSyncSettings.load().hostRegistry;
        final claimed = registry[claimedClientId];
        expect(claimed, isNotNull);
        expect(claimed!.deviceToken, claimedDeviceToken);
        expect(claimed.deviceName, claimedClientName);
        expect(claimed.hostDeviceId, hostDeviceId);
        expect(claimed.pairedAt, claimedAt);
        expect(claimed.lastSeenAt, claimedAt);
        expect(claimed.source, 'direct_pairing_claim');
        expect(find.text(tr.text('pairing_status_consumed')), findsOneWidget);
      }, () => client);
      await fixture.close();
    },
  );
}
