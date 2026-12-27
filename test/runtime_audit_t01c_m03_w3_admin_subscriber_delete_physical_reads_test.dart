import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/account_auth_service.dart';
import 'package:ventio/features/admin/admin_subscribers_page.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

Future<String> _readPersistedAdminCache(M03Fixture fixture) async {
  final row = await fixture.database.customSelect(
    'SELECT value FROM local_key_values WHERE key = ?',
    variables: <Variable<Object>>[
      Variable<String>(AccountAuthCache.key),
    ],
  ).getSingle();
  return row.read<String>('value');
}

void main() {
  testWidgets(
    'M03 subscriber deletion leaves the persisted local admin cache unchanged',
    (tester) async {
      final fixture = await m03OpenWidgetFixture(tester);
      await AccountAuthCache.save(const AccountAuthCache(
        mode: 'admin',
        accountId: 'm03-delete-physical-admin',
        storeId: 'ST-M03-DELETE-PHYSICAL-ADMIN',
        branchId: 'BR-M03-DELETE-PHYSICAL-ADMIN',
        subscriptionStatus: 'active',
        adminToken: 'm03-delete-physical-token',
      ));
      final persistedBefore = await _readPersistedAdminCache(fixture);
      final decodedBefore = jsonDecode(persistedBefore) as Map<String, dynamic>;
      expect(decodedBefore['accountId'], 'm03-delete-physical-admin');

      var receiverDeleted = false;
      final client = MockClient((request) async {
        if (request.method == 'GET' &&
            request.url.path == '/api/admin/subscribers') {
          return http.Response(
            jsonEncode(<String, Object?>{
              'ok': true,
              'summary': <String, Object?>{'total': receiverDeleted ? 0 : 1},
              'subscribers': receiverDeleted
                  ? <Object?>[]
                  : <Object?>[
                      <String, Object?>{
                        'account_id': 'm03-delete-physical-account',
                        'store_id': 'ST-M03-DELETE-PHYSICAL',
                        'subscription_id': 'm03-delete-physical-subscription',
                        'username': 'm03deletephysical',
                        'full_name': 'M03 Delete Physical',
                        'store_slug': 'm03-delete-physical-store',
                        'store_name': 'M03 Delete Physical Store',
                        'plan': 'standard',
                        'subscription_status': 'active',
                        'account_status': 'active',
                        'devices_limit': 3,
                        'device_count': 1,
                        'direct_sync_enabled': false,
                      },
                    ],
            }),
            200,
          );
        }
        if (request.method == 'DELETE' &&
            request.url.path == '/api/admin/subscribers') {
          expect(request.headers['authorization'],
              'Bearer m03-delete-physical-token');
          expect(
            jsonDecode(request.body),
            <String, Object?>{'accountId': 'm03-delete-physical-account'},
          );
          receiverDeleted = true;
          return http.Response('{"ok":true,"message":"deleted"}', 200);
        }
        return http.Response('{"ok":false,"error":"unexpected request"}', 404);
      });
      addTearDown(client.close);

      m03UseWideView(tester);
      await tester.runAsync(() async {
        await http.runWithClient(() async {
          await tester.pumpWidget(m03App(const AdminSubscribersPage()));
          await tester.pumpAndSettle();
          final tr = AppLocalizations.of(
            tester.element(find.byType(AdminSubscribersPage)),
          );
          const loginName = 'm03deletephysical@m03-delete-physical-store';
          expect(find.text(loginName), findsOneWidget);
          await tester.tap(find.byTooltip(tr.text('delete_subscriber')));
          await tester.pumpAndSettle();
          await tester.tap(
            find.widgetWithText(FilledButton, tr.text('delete')),
          );
          await tester.pumpAndSettle();
          expect(receiverDeleted, isTrue);
          expect(find.text(loginName), findsNothing);
        }, () => client);
      });

      final persistedAfter = await _readPersistedAdminCache(fixture);
      expect(persistedAfter, persistedBefore);
      expect(
        (jsonDecode(persistedAfter) as Map<String, dynamic>)['accountId'],
        'm03-delete-physical-admin',
      );
    },
  );
}
