import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/account_auth_service.dart';
import 'package:ventio/features/admin/admin_subscribers_page.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  testWidgets('AUX-023 overlapping reset submissions remain separate requests',
      (tester) async {
    m03UseWideView(tester);
    await m03OpenWidgetFixture(tester);
    await AccountAuthCache.save(const AccountAuthCache(
      mode: 'admin',
      accountId: 'm03-admin-reset-concurrency',
      storeId: '',
      branchId: '',
      subscriptionStatus: 'active',
      adminToken: 'm03-reset-concurrency-token',
    ));
    final resetRequests = <http.Request>[];
    final responses = <Completer<http.Response>>[];
    final client = MockClient((request) async {
      if (request.url.path == '/api/admin/subscribers') {
        return http.Response(
          jsonEncode(<String, Object?>{
            'ok': true,
            'summary': <String, Object?>{
              'accounts': 1,
              'stores': 1,
              'trial_subscriptions': 0,
              'active_subscriptions': 1,
              'expired_trials': 0,
            },
            'subscribers': <Map<String, Object?>>[
              <String, Object?>{
                'account_id': 'm03-reset-concurrency-account',
                'store_id': 'ST-M03-RESET-CONCURRENCY',
                'subscription_id': 'm03-reset-concurrency-subscription',
                'username': 'owner',
                'full_name': 'M03 Reset Concurrency Owner',
                'store_slug': 'm03-reset-concurrency',
                'store_name': 'M03 Reset Concurrency Store',
                'plan': 'standard',
                'subscription_status': 'active',
                'account_status': 'active',
                'devices_limit': 2,
                'device_count': 1,
                'direct_sync_enabled': false,
              },
            ],
          }),
          200,
          headers: const <String, String>{'content-type': 'application/json'},
        );
      }
      if (request.url.path == '/api/admin/password-reset') {
        resetRequests.add(request);
        final response = Completer<http.Response>();
        responses.add(response);
        return response.future;
      }
      return http.Response('unexpected route', 404);
    });

    await http.runWithClient(() async {
      await tester.pumpWidget(m03App(const AdminSubscribersPage()));
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(
        tester.element(find.byType(AdminSubscribersPage)),
      );
      final resetAction = find.byTooltip(tr.text('issue_password_reset'));

      await tester.tap(resetAction);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(TextField),
        ),
        'first operator request',
      );
      await tester.tap(
        find.widgetWithText(FilledButton, tr.text('issue_password_reset')),
      );
      await tester.pump();
      await tester.pump();
      expect(resetRequests, hasLength(1));

      await tester.tap(resetAction);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(TextField),
        ),
        'second operator request',
      );
      await tester.tap(
        find.widgetWithText(FilledButton, tr.text('issue_password_reset')),
      );
      await tester.pump();
      await tester.pump();
      expect(resetRequests, hasLength(2));

      responses[0].complete(http.Response(
        '{"ok":true,"resetCode":"M03-FIRST-RESET-CODE"}',
        200,
      ));
      responses[1].complete(http.Response(
        '{"ok":true,"resetCode":"M03-SECOND-RESET-CODE"}',
        200,
      ));
      await tester.pumpAndSettle();
      expect(find.text('M03-FIRST-RESET-CODE'), findsOneWidget);
      expect(find.text('M03-SECOND-RESET-CODE'), findsOneWidget);
    }, () => client);

    expect(jsonDecode(resetRequests[0].body), <String, String>{
      'accountId': 'm03-reset-concurrency-account',
      'reason': 'first operator request',
    });
    expect(jsonDecode(resetRequests[1].body), <String, String>{
      'accountId': 'm03-reset-concurrency-account',
      'reason': 'second operator request',
    });
  });
}
