import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/account_auth_service.dart';
import 'package:ventio/features/admin/admin_subscribers_page.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('failed subscriber edit leaves the displayed profile unchanged',
      (tester) async {
    final fixture = await m03OpenWidgetFixture(tester);
    await AccountAuthCache.save(const AccountAuthCache(
      mode: 'admin',
      accountId: 'm03-admin-account',
      storeId: 'ST-M03-ADMIN',
      branchId: 'BR-M03-ADMIN',
      subscriptionStatus: 'active',
      adminToken: 'm03-admin-subscriber-failure-token',
    ));
    var patchCount = 0;
    final client = MockClient((request) async {
      if (request.method == 'GET' &&
          request.url.path == '/api/admin/subscribers') {
        return http.Response(
          jsonEncode(<String, Object?>{
            'ok': true,
            'summary': <String, Object?>{'total': 1},
            'subscribers': <Object?>[
              <String, Object?>{
                'account_id': 'm03-subscriber-failure-01',
                'store_id': 'ST-M03-SUB-FAIL',
                'subscription_id': 'm03-subscription-failure-01',
                'username': 'm03failure',
                'full_name': 'M03 subscriber before failed edit',
                'store_slug': 'm03-failure-store',
                'store_name': 'M03 Failure Store',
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
        patchCount += 1;
        return http.Response('{"ok":false,"error":"injected failure"}', 503);
      }
      return http.Response('{"ok":false,"error":"unexpected request"}', 404);
    });

    m03UseWideView(tester);
    await http.runWithClient(() async {
      await tester.pumpWidget(m03App(const AdminSubscribersPage()));
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(
        tester.element(find.byType(AdminSubscribersPage)),
      );
      expect(find.text('M03 subscriber before failed edit'), findsOneWidget);
      await tester.tap(find.byTooltip(tr.text('edit_subscriber')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byWidgetPredicate(
          (widget) =>
              widget is TextField &&
              widget.decoration?.labelText == tr.text('full_name_note'),
        ),
        'M03 attempted profile value',
      );
      await tester.tap(find.widgetWithText(FilledButton, tr.text('save')));
      await tester.pumpAndSettle();

      expect(patchCount, 1);
      expect(find.text(tr.text('edit_subscriber')), findsOneWidget);
      expect(find.text('M03 attempted profile value'), findsNothing);
      expect(find.text('M03 subscriber before failed edit'), findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, tr.text('cancel')));
      await tester.pumpAndSettle();
      expect(find.text('M03 subscriber before failed edit'), findsOneWidget);
    }, () => client);
  });
}
