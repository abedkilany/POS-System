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
    'M03 subscriber register requires an admin token before requesting data',
    (tester) async {
      m03UseWideView(tester);
      final fixture = await m03OpenWidgetFixture(tester);
      await AccountAuthCache.save(const AccountAuthCache(
        mode: 'admin',
        accountId: 'm03-admin-no-token',
        storeId: '',
        branchId: '',
        subscriptionStatus: 'active',
      ));
      var requestCount = 0;
      final client = MockClient((_) async {
        requestCount += 1;
        return http.Response('unexpected request', 500);
      });

      await http.runWithClient(() async {
        await tester.pumpWidget(m03App(const AdminSubscribersPage()));
        await tester.pumpAndSettle();
      }, () => client);

      expect(requestCount, 0);
      expect(
        find.text('Please sign in again as admin@ventio.'),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'M03 subscriber register renders bounded data from the admin response',
    (tester) async {
      m03UseWideView(tester);
      final fixture = await m03OpenWidgetFixture(tester);
      await AccountAuthCache.save(const AccountAuthCache(
        mode: 'admin',
        accountId: 'm03-admin-account',
        storeId: '',
        branchId: '',
        subscriptionStatus: 'active',
        adminToken: 'm03-platform-admin-token',
      ));
      http.Request? captured;
      final client = MockClient((request) async {
        captured = request;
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
                'account_id': 'm03-subscriber-account',
                'store_id': 'ST-M03-SUBSCRIBER',
                'subscription_id': 'm03-subscriber-subscription',
                'username': 'owner',
                'full_name': 'M03 Subscriber Owner',
                'store_slug': 'm03-subscriber',
                'store_name': 'M03 Subscriber Store',
                'plan': 'standard',
                'subscription_status': 'active',
                'account_status': 'active',
                'devices_limit': 'not-a-number',
                'device_count': 'unavailable',
                'direct_sync_enabled': false,
                'trial_ends_at': 'not-a-date',
              },
            ],
          }),
          200,
          headers: const <String, String>{
            'content-type': 'application/json',
          },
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
      expect(
        captured!.headers['Authorization'],
        'Bearer m03-platform-admin-token',
      );
      expect(find.text('owner@m03-subscriber'), findsOneWidget);
      expect(find.text('M03 Subscriber Store'), findsOneWidget);
      expect(find.text('0/0'), findsOneWidget);
      expect(find.text(tr.text('no_trial_date')), findsOneWidget);
      for (final entry in <String, String>{
        'accounts': '1',
        'stores': '1',
        'trial_status': '0',
        'active': '1',
        'expired_trials': '0',
      }.entries) {
        final card = find.widgetWithText(Card, tr.text(entry.key));
        expect(
          find.descendant(of: card, matching: find.text(entry.value)),
          findsOneWidget,
        );
      }
    },
  );
}
