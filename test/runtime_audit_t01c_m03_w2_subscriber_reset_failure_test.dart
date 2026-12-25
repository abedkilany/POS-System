import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/account_auth_service.dart';
import 'package:ventio/features/admin/admin_subscribers_page.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  testWidgets('AUX-023 failed reset response is shown without success code',
      (tester) async {
    m03UseWideView(tester);
    await m03OpenWidgetFixture(tester);
    await AccountAuthCache.save(const AccountAuthCache(
      mode: 'admin',
      accountId: 'm03-admin-reset-failure',
      storeId: '',
      branchId: '',
      subscriptionStatus: 'active',
      adminToken: 'm03-reset-failure-token',
    ));
    final resetRequests = <http.Request>[];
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
                'account_id': 'm03-reset-failure-account',
                'store_id': 'ST-M03-RESET-FAILURE',
                'subscription_id': 'm03-reset-failure-subscription',
                'username': 'owner',
                'full_name': 'M03 Reset Failure Owner',
                'store_slug': 'm03-reset-failure',
                'store_name': 'M03 Reset Failure Store',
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
        return http.Response(
          '{"ok":false,"message":"Reset service unavailable"}',
          503,
          headers: const <String, String>{'content-type': 'application/json'},
        );
      }
      return http.Response('unexpected route', 404);
    });

    await http.runWithClient(() async {
      await tester.pumpWidget(m03App(const AdminSubscribersPage()));
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(
        tester.element(find.byType(AdminSubscribersPage)),
      );
      await tester.tap(find.byTooltip(tr.text('issue_password_reset')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(TextField),
        ),
        'operator requested recovery',
      );
      await tester.tap(
        find.widgetWithText(FilledButton, tr.text('issue_password_reset')),
      );
      await tester.pumpAndSettle();

      expect(find.text('Reset service unavailable'), findsOneWidget);
      expect(find.text(tr.text('reset_code_issued')), findsNothing);
      expect(find.textContaining('M03-RESET-'), findsNothing);
    }, () => client);

    expect(resetRequests, hasLength(1));
    expect(resetRequests.single.method, 'POST');
    expect(resetRequests.single.headers['Authorization'],
        'Bearer m03-reset-failure-token');
    expect(jsonDecode(resetRequests.single.body), <String, String>{
      'accountId': 'm03-reset-failure-account',
      'reason': 'operator requested recovery',
    });
  });
}
