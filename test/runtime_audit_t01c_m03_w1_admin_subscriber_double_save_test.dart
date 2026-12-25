import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/account_auth_service.dart';
import 'package:ventio/features/admin/admin_subscribers_page.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('overlapping subscriber saves submit the same update twice',
      (tester) async {
    final fixture = await m03OpenWidgetFixture(tester);
    await AccountAuthCache.save(const AccountAuthCache(
      mode: 'admin',
      accountId: 'm03-admin-double-save',
      storeId: 'ST-M03-DOUBLE-SAVE',
      branchId: 'BR-M03-DOUBLE-SAVE',
      subscriptionStatus: 'active',
      adminToken: 'm03-admin-double-save-token',
    ));
    final patchRequests = <http.Request>[];
    final responses = <Completer<http.Response>>[];
    final client = MockClient((request) async {
      if (request.method == 'GET' &&
          request.url.path == '/api/admin/subscribers') {
        return http.Response(
          jsonEncode(<String, Object?>{
            'ok': true,
            'summary': <String, Object?>{'total': 1},
            'subscribers': <Object?>[
              <String, Object?>{
                'account_id': 'm03-double-save-account',
                'store_id': 'ST-M03-DOUBLE-SAVE',
                'subscription_id': 'm03-double-save-subscription',
                'username': 'm03doublesave',
                'full_name': 'Before double save',
                'store_slug': 'm03-double-save',
                'store_name': 'Double Save Store',
                'plan': 'pro',
                'subscription_status': 'active',
                'account_status': 'active',
                'devices_limit': 5,
                'device_count': 1,
                'direct_sync_enabled': false,
              },
            ],
          }),
          200,
        );
      }
      if (request.method == 'PATCH' &&
          request.url.path == '/api/admin/subscribers') {
        patchRequests.add(request);
        final response = Completer<http.Response>();
        responses.add(response);
        return response.future;
      }
      return http.Response('unexpected request', 404);
    });

    m03UseWideView(tester);
    await http.runWithClient(() async {
      await tester.pumpWidget(m03App(const AdminSubscribersPage()));
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(
        tester.element(find.byType(AdminSubscribersPage)),
      );
      await tester.tap(find.byTooltip(tr.text('edit_subscriber')));
      await tester.pumpAndSettle();
      final save = find.widgetWithText(FilledButton, tr.text('save'));

      await tester.tap(save);
      await tester.pump();
      await tester.tap(save);
      await tester.pump();

      expect(patchRequests, hasLength(2));
      final firstBody = jsonDecode(patchRequests[0].body) as Map<String, dynamic>;
      final secondBody = jsonDecode(patchRequests[1].body) as Map<String, dynamic>;
      expect(firstBody, secondBody);
      expect(firstBody['accountId'], 'm03-double-save-account');
      for (final response in responses) {
        response.complete(http.Response('{"ok":true}', 200));
      }
      await tester.pumpAndSettle();
    }, () => client);
  });
}
