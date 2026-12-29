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

  testWidgets(
    'R17-A07-W1-01 overlapping subscriber saves issue one PATCH and unlock after failure',
    (tester) async {
      m03UseWideView(tester);
      await m03OpenWidgetFixture(tester);
      final firstPatch = Completer<http.Response>();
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
                    'accountId': 'audit-concurrency-account',
                    'storeId': 'ST-AUDIT-CONCURRENCY',
                    'subscriptionId': 'audit-concurrency-subscription',
                    'username': 'owner',
                    'fullName': 'Store Owner',
                    'storeSlug': 'concurrency-store',
                    'storeName': 'Concurrency Store',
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
            if (patchRequests.length == 1) return firstPatch.future;
            return http.Response(
              '{"ok":true,"message":"updated"}',
              200,
              headers: const <String, String>{
                'content-type': 'application/json',
              },
            );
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
      final save = find.widgetWithText(FilledButton, tr.text('save'));
      expect(save, findsOneWidget);

      await tester.tap(save);
      await tester.pump();
      expect(patchRequests, hasLength(1));
      expect(tester.widget<FilledButton>(save).onPressed, isNull);

      await tester.tap(save);
      await tester.pump();
      expect(patchRequests, hasLength(1));

      firstPatch.complete(http.Response(
        '{"ok":false,"message":"temporary rejection"}',
        503,
        headers: const <String, String>{'content-type': 'application/json'},
      ));
      await tester.pumpAndSettle();
      expect(save, findsOneWidget);
      expect(tester.widget<FilledButton>(save).onPressed, isNotNull);

      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(patchRequests, hasLength(2));
      expect(find.byType(AlertDialog), findsNothing);
    },
  );
}
