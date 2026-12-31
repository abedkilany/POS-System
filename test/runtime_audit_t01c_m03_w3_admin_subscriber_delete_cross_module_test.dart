import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/account_auth_service.dart';
import 'package:ventio/features/admin/admin_subscribers_page.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

Map<String, Object?> _subscriberJson() => <String, Object?>{
      'account_id': 'm03-delete-cross-account',
      'store_id': 'ST-M03-DELETE-CROSS',
      'subscription_id': 'm03-delete-cross-subscription',
      'username': 'm03deleteuser',
      'full_name': 'M03 Delete Cross Module',
      'store_slug': 'm03-delete-store',
      'store_name': 'M03 Delete Store',
      'plan': 'standard',
      'subscription_status': 'active',
      'account_status': 'active',
      'devices_limit': 3,
      'device_count': 1,
      'direct_sync_enabled': false,
    };

void main() {
  testWidgets(
    'M03 confirmed subscriber delete reaches endpoint and refreshes the page',
    (tester) async {
      await m03OpenWidgetFixture(tester);
      await AccountAuthCache.save(const AccountAuthCache(
        mode: 'admin',
        accountId: 'm03-delete-admin',
        storeId: 'ST-M03-DELETE-ADMIN',
        branchId: 'BR-M03-DELETE-ADMIN',
        subscriptionStatus: 'active',
        adminToken: 'm03-delete-admin-token',
      ));

      var deletedAtReceiver = false;
      final requests = <String>[];
      final client = MockClient((request) async {
        requests.add('${request.method} ${request.url.path}');
        if (request.method == 'GET' &&
            request.url.path == '/api/admin/subscribers') {
          return http.Response(
            jsonEncode(<String, Object?>{
              'ok': true,
              'summary': <String, Object?>{'total': deletedAtReceiver ? 0 : 1},
              'subscribers': deletedAtReceiver
                  ? <Object?>[]
                  : <Object?>[_subscriberJson()],
            }),
            200,
          );
        }
        if (request.method == 'DELETE' &&
            request.url.path == '/api/admin/subscribers') {
          expect(request.headers['authorization'],
              'Bearer m03-delete-admin-token');
          expect(
            jsonDecode(request.body),
            <String, Object?>{'accountId': 'm03-delete-cross-account'},
          );
          deletedAtReceiver = true;
          return http.Response(
            '{"ok":true,"message":"M03 subscriber deleted"}',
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
          final tr = AppLocalizations.of(
            tester.element(find.byType(AdminSubscribersPage)),
          );
          const loginName = 'm03deleteuser@m03-delete-store';
          expect(find.text(loginName), findsOneWidget);
          await tester.tap(find.byTooltip(tr.text('delete_subscriber')));
          await tester.pumpAndSettle();
          await tester.tap(
            find.widgetWithText(FilledButton, tr.text('delete')),
          );
          await tester.pumpAndSettle();
          expect(deletedAtReceiver, isTrue);
          expect(find.text(loginName), findsNothing);
        }, () => client);
      });

      expect(requests, <String>[
        'GET /api/admin/subscribers',
        'DELETE /api/admin/subscribers',
        'GET /api/admin/subscribers',
      ]);
    },
  );
}
