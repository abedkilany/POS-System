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

Map<String, Object?> _subscriber(String suffix) => <String, Object?>{
      'account_id': 'm03-delete-concurrent-account-$suffix',
      'store_id': 'ST-M03-DELETE-CONCURRENT-$suffix',
      'subscription_id': 'm03-delete-concurrent-subscription-$suffix',
      'username': 'm03delete$suffix',
      'full_name': 'M03 Delete $suffix',
      'store_slug': 'm03-delete-concurrent-store',
      'store_name': 'M03 Delete Concurrent Store',
      'plan': 'standard',
      'subscription_status': 'active',
      'account_status': 'active',
      'devices_limit': 3,
      'device_count': 1,
      'direct_sync_enabled': false,
    };

Widget _twoAdminPages() => MaterialApp(
      home: Row(
        children: [
          Expanded(
            child: m03App(const AdminSubscribersPage(
              key: ValueKey<String>('m03-admin-delete-left'),
            )),
          ),
          Expanded(
            child: m03App(const AdminSubscribersPage(
              key: ValueKey<String>('m03-admin-delete-right'),
            )),
          ),
        ],
      ),
    );

void main() {
  testWidgets(
    'M03 concurrent subscriber deletes preserve both request identities and refresh both pages',
    (tester) async {
      await m03OpenWidgetFixture(tester);
      await AccountAuthCache.save(const AccountAuthCache(
        mode: 'admin',
        accountId: 'm03-delete-concurrent-admin',
        storeId: 'ST-M03-DELETE-CONCURRENT-ADMIN',
        branchId: 'BR-M03-DELETE-CONCURRENT-ADMIN',
        subscriptionStatus: 'active',
        adminToken: 'm03-delete-concurrent-token',
      ));

      const firstId = 'm03-delete-concurrent-account-first';
      const secondId = 'm03-delete-concurrent-account-second';
      final deleteIds = <String>[];
      final bothDeletesReceived = Completer<void>();
      final client = MockClient((request) async {
        if (request.method == 'GET' &&
            request.url.path == '/api/admin/subscribers') {
          final subscribers = <Map<String, Object?>>[
            _subscriber('first'),
            _subscriber('second'),
          ].where((row) => !deleteIds.contains(row['account_id'])).toList();
          return http.Response(
            jsonEncode(<String, Object?>{
              'ok': true,
              'summary': <String, Object?>{'total': subscribers.length},
              'subscribers': subscribers,
            }),
            200,
          );
        }
        if (request.method == 'DELETE' &&
            request.url.path == '/api/admin/subscribers') {
          expect(request.headers['authorization'],
              'Bearer m03-delete-concurrent-token');
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          final accountId = body['accountId'] as String;
          expect(<String>{firstId, secondId}, contains(accountId));
          deleteIds.add(accountId);
          if (deleteIds.length == 2 && !bothDeletesReceived.isCompleted) {
            bothDeletesReceived.complete();
          }
          await bothDeletesReceived.future;
          return http.Response(
            '{"ok":true,"message":"M03 subscriber deleted"}',
            200,
          );
        }
        return http.Response('{"ok":false,"error":"unexpected request"}', 404);
      });
      addTearDown(client.close);

      m03UseWideView(tester);
      await tester.runAsync(() async {
        await http.runWithClient(() async {
          await tester.pumpWidget(_twoAdminPages());
          await tester.pumpAndSettle();
          final left = find.byKey(
            const ValueKey<String>('m03-admin-delete-left'),
          );
          final right = find.byKey(
            const ValueKey<String>('m03-admin-delete-right'),
          );
          final tr = AppLocalizations.of(tester.element(left));
          expect(find.text('m03deletefirst@m03-delete-concurrent-store'),
              findsNWidgets(2));
          expect(find.text('m03deletesecond@m03-delete-concurrent-store'),
              findsNWidgets(2));

          await tester.tap(
            find.descendant(
              of: left,
              matching: find.byTooltip(tr.text('delete_subscriber')),
            ).first,
          );
          await tester.pumpAndSettle();
          await tester.tap(
            find.descendant(
              of: right,
              matching: find.byTooltip(tr.text('delete_subscriber')),
            ).last,
          );
          await tester.pumpAndSettle();

          expect(find.text(tr.format('delete_subscriber_desc', {
            'loginName': 'm03deletefirst@m03-delete-concurrent-store',
          })), findsOneWidget);
          expect(find.text(tr.format('delete_subscriber_desc', {
            'loginName': 'm03deletesecond@m03-delete-concurrent-store',
          })), findsOneWidget);
          final confirmations = tester
              .widgetList<FilledButton>(
                find.widgetWithText(FilledButton, tr.text('delete')),
              )
              .toList(growable: false);
          expect(confirmations, hasLength(2));
          confirmations.first.onPressed!.call();
          confirmations.last.onPressed!.call();
          await tester.pumpAndSettle();

          expect(find.text('m03deletefirst@m03-delete-concurrent-store'),
              findsNothing);
          expect(find.text('m03deletesecond@m03-delete-concurrent-store'),
              findsNothing);
        }, () => client);
      });

      expect(deleteIds.toSet(), <String>{firstId, secondId});
      expect(deleteIds, hasLength(2));
    },
  );
}
