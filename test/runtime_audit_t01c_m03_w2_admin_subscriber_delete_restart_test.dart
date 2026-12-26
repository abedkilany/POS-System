import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/account_auth_service.dart';
import 'package:ventio/features/admin/admin_subscribers_page.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

Map<String, Object?> _subscriber() => <String, Object?>{
      'account_id': 'm03-delete-restart-account',
      'store_id': 'ST-M03-DELETE-RESTART',
      'subscription_id': 'm03-delete-restart-subscription',
      'username': 'm03deleterestart',
      'full_name': 'M03 Delete Restart Owner',
      'store_slug': 'm03-delete-restart',
      'store_name': 'M03 Delete Restart Store',
      'plan': 'standard',
      'subscription_status': 'active',
      'account_status': 'active',
      'devices_limit': 2,
      'device_count': 1,
      'direct_sync_enabled': false,
    };

void main() {
  testWidgets(
    'M03 confirmed subscriber deletion remains absent after page remount',
    (tester) async {
      m03UseWideView(tester);
      await m03OpenWidgetFixture(tester);
      await AccountAuthCache.save(const AccountAuthCache(
        mode: 'admin',
        accountId: 'm03-delete-restart-admin',
        storeId: 'ST-M03-DELETE-RESTART-ADMIN',
        branchId: 'BR-M03-DELETE-RESTART-ADMIN',
        subscriptionStatus: 'active',
        adminToken: 'm03-delete-restart-token',
      ));

      var subscriberPresent = true;
      var listRequests = 0;
      var deleteRequests = 0;
      final client = MockClient((request) async {
        if (request.method == 'GET' &&
            request.url.path == '/api/admin/subscribers') {
          listRequests++;
          final subscribers = subscriberPresent
              ? <Map<String, Object?>>[_subscriber()]
              : <Map<String, Object?>>[];
          return http.Response(
            jsonEncode(<String, Object?>{
              'ok': true,
              'summary': <String, Object?>{'total': subscribers.length},
              'subscribers': subscribers,
            }),
            200,
            headers: const <String, String>{'content-type': 'application/json'},
          );
        }
        if (request.method == 'DELETE' &&
            request.url.path == '/api/admin/subscribers') {
          deleteRequests++;
          expect(request.headers['authorization'],
              'Bearer m03-delete-restart-token');
          expect(jsonDecode(request.body), <String, Object?>{
            'accountId': 'm03-delete-restart-account',
          });
          subscriberPresent = false;
          return http.Response(
            '{"ok":true,"message":"M03 subscriber deleted"}',
            200,
            headers: const <String, String>{'content-type': 'application/json'},
          );
        }
        return http.Response('{"ok":false,"error":"unexpected request"}', 404);
      });
      addTearDown(client.close);

      await http.runWithClient(() async {
        await tester.pumpWidget(m03App(const AdminSubscribersPage()));
        await tester.pumpAndSettle();
        expect(find.text('m03deleterestart@m03-delete-restart'), findsOneWidget);

        final tr = AppLocalizations.of(
          tester.element(find.byType(AdminSubscribersPage)),
        );
        await tester.tap(find.byTooltip(tr.text('delete_subscriber')));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(FilledButton, tr.text('delete')));
        await tester.pumpAndSettle();
        expect(find.text('m03deleterestart@m03-delete-restart'), findsNothing);

        // A fresh page instance re-fetches the server-backed subscriber list.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        await tester.pumpWidget(m03App(const AdminSubscribersPage()));
        await tester.pumpAndSettle();
        expect(find.text('m03deleterestart@m03-delete-restart'), findsNothing);
      }, () => client);

      expect(deleteRequests, 1);
      expect(listRequests, 3);
    },
  );
}
