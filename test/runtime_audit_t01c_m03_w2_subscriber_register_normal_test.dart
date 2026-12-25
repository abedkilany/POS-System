import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/account_auth_service.dart';
import 'package:ventio/features/admin/admin_subscribers_page.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  testWidgets('AUX-028 admin subscriber register shows a valid response',
      (tester) async {
    m03UseWideView(tester);
    await m03OpenWidgetFixture(tester);
    await AccountAuthCache.save(const AccountAuthCache(
      mode: 'admin',
      accountId: 'm03-admin-register-normal',
      storeId: '',
      branchId: '',
      subscriptionStatus: 'active',
      adminToken: 'm03-register-normal-token',
    ));
    http.Request? captured;
    final client = MockClient((request) async {
      captured = request;
      return http.Response(
        jsonEncode(<String, Object?>{
          'ok': true,
          'summary': <String, Object?>{
            'accounts': 2,
            'stores': 1,
            'trial_subscriptions': 1,
            'active_subscriptions': 1,
            'expired_trials': 0,
          },
          'subscribers': <Map<String, Object?>>[
            <String, Object?>{
              'account_id': 'm03-register-normal-account',
              'store_id': 'ST-M03-REGISTER-NORMAL',
              'subscription_id': 'm03-register-normal-subscription',
              'username': 'owner',
              'full_name': 'M03 Register Owner',
              'store_slug': 'm03-register-normal',
              'store_name': 'M03 Register Store',
              'plan': 'standard',
              'subscription_status': 'active',
              'account_status': 'active',
              'devices_limit': 3,
              'device_count': 2,
              'direct_sync_enabled': true,
              'trial_ends_at': '2026-09-10T00:00:00Z',
            },
          ],
        }),
        200,
        headers: const <String, String>{'content-type': 'application/json'},
      );
    });

    await http.runWithClient(() async {
      await tester.pumpWidget(m03App(const AdminSubscribersPage()));
      await tester.pumpAndSettle();
    }, () => client);

    final tr = AppLocalizations.of(
      tester.element(find.byType(AdminSubscribersPage)),
    );
    expect(captured, isNotNull);
    expect(captured!.method, 'GET');
    expect(captured!.url.path, '/api/admin/subscribers');
    expect(captured!.headers['Authorization'],
        'Bearer m03-register-normal-token');
    expect(find.text('owner@m03-register-normal'), findsOneWidget);
    expect(find.text('M03 Register Store'), findsOneWidget);
    expect(find.text('2/3'), findsOneWidget);
    expect(find.textContaining('2026-09-10'), findsOneWidget);
    expect(find.text(tr.text('no_trial_date')), findsNothing);
    for (final entry in <String, String>{
      'accounts': '2',
      'stores': '1',
      'trial_status': '1',
      'active': '1',
      'expired_trials': '0',
    }.entries) {
      final card = find.widgetWithText(Card, tr.text(entry.key));
      expect(
        find.descendant(of: card, matching: find.text(entry.value)),
        findsOneWidget,
      );
    }
  });
}
