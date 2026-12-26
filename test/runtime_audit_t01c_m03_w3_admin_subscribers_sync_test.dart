import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/account_auth_service.dart';
import 'package:ventio/features/admin/admin_subscribers_page.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

Map<String, Object?> _subscriber(String fullName) => <String, Object?>{
      'account_id': 'm03-sync-subscriber',
      'store_id': 'ST-M03-SYNC-SUBSCRIBER',
      'subscription_id': 'm03-sync-plan',
      'username': 'm03syncuser',
      'full_name': fullName,
      'store_slug': 'm03-sync-store',
      'store_name': 'M03 Sync Store',
      'plan': 'standard',
      'subscription_status': 'active',
      'account_status': 'active',
      'devices_limit': 3,
      'device_count': 1,
      'direct_sync_enabled': false,
    };

void main() {
  testWidgets(
    'M03 subscriber refresh syncs the latest receiver row into the admin page',
    (tester) async {
      final fixture = await m03OpenWidgetFixture(tester);
      await AccountAuthCache.save(const AccountAuthCache(
        mode: 'admin',
        accountId: 'm03-sync-admin',
        storeId: 'ST-M03-SYNC-ADMIN',
        branchId: 'BR-M03-SYNC-ADMIN',
        subscriptionStatus: 'active',
        adminToken: 'm03-sync-admin-token',
      ));
      var remoteName = 'M03 Sync Initial';
      final requests = <http.Request>[];
      final client = MockClient((request) async {
        requests.add(request);
        if (request.method == 'GET' &&
            request.url.path == '/api/admin/subscribers') {
          return http.Response(
            jsonEncode(<String, Object?>{
              'ok': true,
              'summary': <String, Object?>{'total': 1},
              'subscribers': <Object?>[_subscriber(remoteName)],
            }),
            200,
          );
        }
        return http.Response('{"ok":false,"error":"unexpected request"}', 404);
      });
      addTearDown(client.close);

      m03UseWideView(tester);
      await tester.runAsync(() async {
        await http.runWithClient(() async {
          await tester.pumpWidget(m03App(const AdminSubscribersPage()));
          await tester.pumpAndSettle();
          expect(find.text('M03 Sync Initial'), findsOneWidget);

          remoteName = 'M03 Sync Updated';
          final tr = AppLocalizations.of(
            tester.element(find.byType(AdminSubscribersPage)),
          );
          await tester.tap(
            find.widgetWithText(FilledButton, tr.text('refresh')),
          );
          await tester.pumpAndSettle();
          expect(find.text('M03 Sync Initial'), findsNothing);
          expect(find.text('M03 Sync Updated'), findsOneWidget);
        }, () => client);
      });

      expect(requests, hasLength(2));
      expect(requests.every((request) => request.method == 'GET'), isTrue);
      expect(
        requests.every((request) =>
            request.headers['authorization'] ==
            'Bearer m03-sync-admin-token'),
        isTrue,
      );
    },
  );
}
