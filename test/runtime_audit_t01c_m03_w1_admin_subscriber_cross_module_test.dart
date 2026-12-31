import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/account_auth_service.dart';
import 'package:ventio/features/admin/admin_subscribers_page.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'admin subscriber edit reaches the account login consumer',
    (tester) async {
      await m03OpenWidgetFixture(tester);
      await AccountAuthCache.save(const AccountAuthCache(
        mode: 'admin',
        accountId: 'm03-admin-cross-module',
        storeId: 'ST-M03-ADMIN-CROSS',
        branchId: 'BR-M03-ADMIN-CROSS',
        subscriptionStatus: 'active',
        adminToken: 'm03-admin-cross-module-token',
      ));

      var directSyncEnabled = false;
      var patchCount = 0;
      final client = MockClient((request) async {
        if (request.method == 'GET' &&
            request.url.path == '/api/admin/subscribers') {
          return http.Response(
            jsonEncode(<String, Object?>{
              'ok': true,
              'summary': <String, Object?>{'total': 1},
              'subscribers': <Object?>[
                <String, Object?>{
                  'account_id': 'm03-cross-account',
                  'store_id': 'ST-M03-CROSS-CONSUMER',
                  'subscription_id': 'm03-cross-subscription',
                  'username': 'm03crossconsumer',
                  'full_name': 'Cross module subscriber',
                  'store_slug': 'm03-cross-consumer',
                  'store_name': 'M03 Cross Consumer',
                  'plan': 'pro',
                  'subscription_status': 'active',
                  'account_status': 'active',
                  'devices_limit': 3,
                  'device_count': 1,
                  'direct_sync_enabled': directSyncEnabled,
                },
              ],
            }),
            200,
          );
        }
        if (request.method == 'PATCH' &&
            request.url.path == '/api/admin/subscribers') {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          expect(body['accountId'], 'm03-cross-account');
          directSyncEnabled = body['directSyncEnabled'] == true;
          patchCount += 1;
          return http.Response('{"ok":true}', 200);
        }
        if (request.method == 'POST' &&
            request.url.path == '/api/auth/login') {
          return http.Response(
            jsonEncode(<String, Object?>{
              'ok': true,
              'accountId': 'm03-cross-account',
              'storeId': 'ST-M03-CROSS-CONSUMER',
              'branchId': 'BR-M03-CROSS-CONSUMER',
              'directSyncEnabled': directSyncEnabled,
            }),
            200,
          );
        }
        return http.Response('{"ok":false,"error":"unexpected request"}', 404);
      });

      m03UseWideView(tester);
      await tester.runAsync(() async {
        await http.runWithClient(() async {
          await tester.pumpWidget(m03App(const AdminSubscribersPage()));
          await tester.pumpAndSettle();
          final tr = AppLocalizations.of(
            tester.element(find.byType(AdminSubscribersPage)),
          );
          await tester.tap(find.byTooltip(tr.text('edit_subscriber')));
          await tester.pumpAndSettle();
          await tester.tap(
            find.widgetWithText(SwitchListTile, tr.text('direct_sync')),
          );
          await tester.tap(find.widgetWithText(FilledButton, tr.text('save')));
          await tester.pumpAndSettle();
        }, () => client);
      });

      expect(patchCount, 1);
      expect(directSyncEnabled, isTrue);
      final login = await AccountAuthService(client: client).login(
        username: 'm03crossconsumer',
        password: 'isolated-login-password',
      );
      expect(login.ok, isTrue);
      expect(login.accountId, 'm03-cross-account');
      expect(login.directSyncEnabled, isTrue);
    },
  );
}
