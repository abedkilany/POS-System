import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/account_auth_service.dart';
import 'package:ventio/features/admin/admin_subscribers_page.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  testWidgets('AUX-023 reset code flows from admin action to operator dialog',
      (tester) async {
    m03UseWideView(tester);
    await m03OpenWidgetFixture(tester);
    await AccountAuthCache.save(const AccountAuthCache(
      mode: 'admin',
      accountId: 'm03-admin-reset-flow',
      storeId: '',
      branchId: '',
      subscriptionStatus: 'active',
      adminToken: 'm03-reset-flow-token',
    ));
    final requests = <http.Request>[];
    final client = MockClient((request) async {
      requests.add(request);
      if (request.method == 'GET') {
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
                'account_id': 'm03-reset-flow-account',
                'store_id': 'ST-M03-RESET-FLOW',
                'subscription_id': 'm03-reset-flow-subscription',
                'username': 'owner',
                'full_name': 'M03 Reset Flow Owner',
                'store_slug': 'm03-reset-flow',
                'store_name': 'M03 Reset Flow Store',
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
      return http.Response(
        '{"ok":true,"resetCode":"M03-OPERATOR-RESET-CODE"}',
        200,
        headers: const <String, String>{'content-type': 'application/json'},
      );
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
        'owner requested recovery',
      );
      await tester.tap(
        find.widgetWithText(FilledButton, tr.text('issue_password_reset')),
      );
      await tester.pumpAndSettle();
      expect(find.text(tr.text('reset_code_issued')), findsOneWidget);
      expect(find.text('M03-OPERATOR-RESET-CODE'), findsOneWidget);
    }, () => client);

    final resetRequest = requests.singleWhere(
      (request) => request.url.path == '/api/admin/password-reset',
    );
    expect(resetRequest.method, 'POST');
    expect(resetRequest.headers['Authorization'], 'Bearer m03-reset-flow-token');
    final requestBody = jsonDecode(resetRequest.body) as Map<String, dynamic>;
    expect(requestBody.keys.toSet(), <String>{
      'requestId',
      'accountId',
      'reason',
    });
    expect(requestBody['requestId'], isA<String>());
    expect((requestBody['requestId'] as String).trim(), isNotEmpty);
    expect(requestBody['accountId'], 'm03-reset-flow-account');
    expect(requestBody['reason'], 'owner requested recovery');
  });
}
