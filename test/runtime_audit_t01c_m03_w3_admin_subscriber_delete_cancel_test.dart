import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/account_auth_service.dart';
import 'package:ventio/features/admin/admin_subscribers_page.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  testWidgets(
    'M03 cancelling subscriber deletion preserves the list and sends no DELETE',
    (tester) async {
      await m03OpenWidgetFixture(tester);
      await AccountAuthCache.save(const AccountAuthCache(
        mode: 'admin',
        accountId: 'm03-cancel-admin',
        storeId: 'ST-M03-CANCEL-ADMIN',
        branchId: 'BR-M03-CANCEL-ADMIN',
        subscriptionStatus: 'active',
        adminToken: 'm03-cancel-admin-token',
      ));

      var listRequests = 0;
      var deleteRequests = 0;
      final client = MockClient((request) async {
        if (request.method == 'GET' &&
            request.url.path == '/api/admin/subscribers') {
          listRequests++;
          return http.Response(
            jsonEncode(<String, Object?>{
              'ok': true,
              'summary': <String, Object?>{'total': 1},
              'subscribers': <Object?>[
                <String, Object?>{
                  'account_id': 'm03-cancel-account',
                  'store_id': 'ST-M03-CANCEL-SUBSCRIBER',
                  'subscription_id': 'm03-cancel-subscription',
                  'username': 'm03canceluser',
                  'full_name': 'M03 Cancel Subscriber',
                  'store_slug': 'm03-cancel-store',
                  'store_name': 'M03 Cancel Store',
                  'plan': 'standard',
                  'subscription_status': 'active',
                  'account_status': 'active',
                  'devices_limit': 3,
                  'device_count': 1,
                  'direct_sync_enabled': false,
                },
              ],
            }),
            200,
          );
        }
        if (request.method == 'DELETE' &&
            request.url.path == '/api/admin/subscribers') {
          deleteRequests++;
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
          expect(find.text('m03canceluser@m03-cancel-store'), findsOneWidget);
          await tester.tap(find.byTooltip(tr.text('delete_subscriber')));
          await tester.pumpAndSettle();
          expect(find.text(tr.text('delete_subscriber') + '?'), findsOneWidget);
          await tester.tap(find.widgetWithText(TextButton, tr.text('cancel')));
          await tester.pumpAndSettle();
          expect(find.text('m03canceluser@m03-cancel-store'), findsOneWidget);
        }, () => client);
      });

      expect(listRequests, 1);
      expect(deleteRequests, 0);
    },
  );
}
