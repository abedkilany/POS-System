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

  testWidgets(
    'R17-A07-W1-02 thrown subscriber update keeps the draft and unlocks retry',
    (tester) async {
      m03UseWideView(tester);
      await m03OpenWidgetFixture(tester);
      final patchRequests = <http.Request>[];
      final service = AccountAuthService(
        client: MockClient((request) async {
          if (request.method == 'GET' &&
              request.url.path == '/api/admin/subscribers') {
            return http.Response(
              jsonEncode(<String, dynamic>{
                'ok': true,
                'subscribers': <Map<String, dynamic>>[
                  <String, dynamic>{
                    'accountId': 'audit-atomicity-account',
                    'storeId': 'ST-AUDIT-ATOMICITY',
                    'subscriptionId': 'audit-atomicity-subscription',
                    'username': 'owner',
                    'fullName': 'Store Owner',
                    'storeSlug': 'atomicity-store',
                    'storeName': 'Atomicity Store',
                    'plan': 'trial',
                    'subscriptionStatus': 'trial',
                    'accountStatus': 'active',
                    'devicesLimit': 2,
                    'deviceCount': 1,
                    'directSyncEnabled': false,
                  },
                ],
              }),
              200,
              headers: const <String, String>{
                'content-type': 'application/json',
              },
            );
          }
          if (request.method == 'PATCH' &&
              request.url.path == '/api/admin/subscribers') {
            patchRequests.add(request);
            throw http.ClientException('controlled transport failure');
          }
          return http.Response('unexpected request', 500);
        }),
      );
      await AccountAuthCache.save(const AccountAuthCache(
        mode: 'admin',
        accountId: 'audit-admin',
        storeId: 'ST-AUDIT-ADMIN',
        branchId: '',
        subscriptionStatus: 'active',
        adminToken: 'audit-admin-token',
      ));

      await tester.pumpWidget(m03App(AdminSubscribersPage(service: service)));
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(
        tester.element(find.byType(AdminSubscribersPage)),
      );
      await tester.tap(find.byTooltip(tr.text('edit_subscriber')));
      await tester.pumpAndSettle();
      final usernameField = find.byWidgetPredicate(
        (widget) =>
            widget is TextField &&
            widget.decoration?.labelText == tr.text('username'),
      );
      await tester.enterText(usernameField, 'edited-owner');
      final save = find.widgetWithText(FilledButton, tr.text('save'));

      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(patchRequests, hasLength(1));
      expect(tester.widget<FilledButton>(save).onPressed, isNotNull);
      expect(tester.widget<TextField>(usernameField).controller!.text,
          'edited-owner');

      await tester.tap(find.text(tr.text('cancel')));
      await tester.pumpAndSettle();
      expect(find.text('owner@atomicity-store'), findsOneWidget);
    },
  );
}
