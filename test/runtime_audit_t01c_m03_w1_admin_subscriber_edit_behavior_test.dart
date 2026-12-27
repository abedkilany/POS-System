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

  testWidgets('admin subscriber edit sends the scoped update and reloads it',
      (tester) async {
    final fixture = await m03OpenWidgetFixture(tester);
    await AccountAuthCache.save(const AccountAuthCache(
      mode: 'admin',
      accountId: 'm03-admin-account',
      storeId: 'ST-M03-ADMIN',
      branchId: 'BR-M03-ADMIN',
      subscriptionStatus: 'active',
      adminToken: 'm03-admin-subscriber-edit-token',
    ));
    var fullName = 'M03 subscriber before';
    var directSyncEnabled = false;
    final patchBodies = <Map<String, dynamic>>[];
    final client = MockClient((request) async {
      if (request.method == 'GET' &&
          request.url.path == '/api/admin/subscribers') {
        return http.Response(
          jsonEncode(<String, Object?>{
            'ok': true,
            'summary': <String, Object?>{'total': 1},
            'subscribers': <Object?>[
              <String, Object?>{
                'account_id': 'm03-subscriber-account-01',
                'store_id': 'ST-M03-SUB-01',
                'subscription_id': 'm03-subscription-01',
                'username': 'm03subscriber',
                'full_name': fullName,
                'store_slug': 'm03-store',
                'store_name': 'M03 Store',
                'plan': 'pro',
                'subscription_status': 'active',
                'account_status': 'active',
                'devices_limit': 5,
                'device_count': 1,
                'direct_sync_enabled': directSyncEnabled,
              },
            ],
          }),
          200,
        );
      }
      if (request.method == 'PATCH' &&
          request.url.path == '/api/admin/subscribers') {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        patchBodies.add(body);
        fullName = body['fullName'] as String;
        directSyncEnabled = body['directSyncEnabled'] == true;
        return http.Response('{"ok":true}', 200);
      }
      if (request.method == 'POST' && request.url.path == '/api/auth/login') {
        return http.Response(
          jsonEncode(<String, Object?>{
            'ok': true,
            'accountId': 'm03-subscriber-account-01',
            'storeId': 'ST-M03-SUB-01',
            'branchId': 'BR-M03-SUB-01',
            'directSyncEnabled': directSyncEnabled,
          }),
          200,
        );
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
      expect(find.text('M03 subscriber before'), findsOneWidget);
      await tester.tap(find.byTooltip(tr.text('edit_subscriber')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(SwitchListTile, tr.text('direct_sync')),
      );

      await tester.enterText(
        find.byWidgetPredicate(
          (widget) =>
              widget is TextField &&
              widget.decoration?.labelText == tr.text('full_name_note'),
        ),
        'M03 subscriber updated',
      );
      await tester.tap(
        find.widgetWithText(FilledButton, tr.text('save')),
      );
      await tester.pumpAndSettle();

      expect(patchBodies, hasLength(1));
      expect(patchBodies.single['accountId'], 'm03-subscriber-account-01');
      expect(patchBodies.single['fullName'], 'M03 subscriber updated');
      expect(patchBodies.single['username'], 'm03subscriber');
      expect(patchBodies.single['directSyncEnabled'], isTrue);
      expect(find.text('M03 subscriber updated'), findsOneWidget);

      await tester.tap(find.byTooltip(tr.text('edit_subscriber')));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, tr.text('save')));
      await tester.pumpAndSettle();

      expect(patchBodies, hasLength(2));
      expect(patchBodies[1]['accountId'], patchBodies[0]['accountId']);
      expect(patchBodies[1]['fullName'], patchBodies[0]['fullName']);
      expect(find.text('M03 subscriber updated'), findsOneWidget);

      await tester.pumpWidget(m03App(const SizedBox.shrink()));
      await tester.pumpAndSettle();
      await tester.pumpWidget(m03App(const AdminSubscribersPage()));
      await tester.pumpAndSettle();
      expect(find.text('M03 subscriber updated'), findsOneWidget);
      expect(find.text(tr.text('enabled')), findsOneWidget);
      final subscriberLogin = await AccountAuthService(client: client).login(
        username: 'm03subscriber',
        password: 'isolated-login-password',
      );
      expect(subscriberLogin.ok, isTrue);
      expect(subscriberLogin.directSyncEnabled, isTrue);
    }, () => client);
  });

  testWidgets('negative subscriber device limit is rejected before a PATCH',
      (tester) async {
    final fixture = await m03OpenWidgetFixture(tester);
    await AccountAuthCache.save(const AccountAuthCache(
      mode: 'admin',
      accountId: 'm03-admin-account',
      storeId: 'ST-M03-ADMIN',
      branchId: 'BR-M03-ADMIN',
      subscriptionStatus: 'active',
      adminToken: 'm03-admin-subscriber-edit-token',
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
                'account_id': 'm03-subscriber-account-02',
                'store_id': 'ST-M03-SUB-02',
                'subscription_id': 'm03-subscription-02',
                'username': 'm03subscriber2',
                'full_name': 'M03 subscriber boundary',
                'store_slug': 'm03-store-2',
                'store_name': 'M03 Store 2',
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
        return http.Response('{"ok":true}', 200);
      }
      return http.Response('{"ok":false}', 404);
    });

    m03UseWideView(tester);
    await http.runWithClient(() async {
      await tester.pumpWidget(m03App(const AdminSubscribersPage()));
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(
        tester.element(find.byType(AdminSubscribersPage)),
      );
      await tester.tap(find.byTooltip(tr.text('edit_subscriber')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byWidgetPredicate(
          (widget) =>
              widget is TextField &&
              widget.decoration?.labelText == tr.text('device_limit'),
        ),
        '-1',
      );
      await tester.tap(find.widgetWithText(FilledButton, tr.text('save')));
      await tester.pumpAndSettle();

      expect(find.text(tr.text('device_limit_cannot_be_negative')), findsOneWidget);
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(patchCount, 0);
      expect(find.text('M03 subscriber boundary'), findsOneWidget);
    }, () => client);
  });

  testWidgets('non-admin account token cannot see or edit admin subscribers',
      (tester) async {
    final fixture = await m03OpenWidgetFixture(tester);
    await AccountAuthCache.save(const AccountAuthCache(
      mode: 'account',
      accountId: 'm03-regular-account',
      storeId: 'ST-M03-REGULAR',
      branchId: 'BR-M03-REGULAR',
      subscriptionStatus: 'active',
      accountToken: 'm03-regular-account-token',
    ));
    final requests = <http.Request>[];
    final client = MockClient((request) async {
      requests.add(request);
      return http.Response(
        '{"ok":false,"error":"Admin access required."}',
        403,
      );
    });

    m03UseWideView(tester);
    await http.runWithClient(() async {
      await tester.pumpWidget(m03App(const AdminSubscribersPage()));
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(
        tester.element(find.byType(AdminSubscribersPage)),
      );

      expect(requests, hasLength(1));
      expect(requests.single.method, 'GET');
      expect(
        requests.single.headers['Authorization'],
        'Bearer m03-regular-account-token',
      );
      expect(find.byTooltip(tr.text('edit_subscriber')), findsNothing);
      expect(find.text('M03 subscriber before'), findsNothing);
      expect(find.text('Admin access required.'), findsOneWidget);
    }, () => client);
  });

  testWidgets('overlapping admin subscriber saves issue separate PATCH requests',
      (tester) async {
    final fixture = await m03OpenWidgetFixture(tester);
    await AccountAuthCache.save(const AccountAuthCache(
      mode: 'admin',
      accountId: 'm03-admin-account',
      storeId: 'ST-M03-ADMIN',
      branchId: 'BR-M03-ADMIN',
      subscriptionStatus: 'active',
      adminToken: 'm03-admin-subscriber-edit-token',
    ));
    final releasePatches = Completer<void>();
    final patchBodies = <Map<String, dynamic>>[];
    final client = MockClient((request) async {
      if (request.method == 'GET' &&
          request.url.path == '/api/admin/subscribers') {
        return http.Response(
          jsonEncode(<String, Object?>{
            'ok': true,
            'summary': <String, Object?>{'total': 1},
            'subscribers': <Object?>[
              <String, Object?>{
                'account_id': 'm03-subscriber-account-03',
                'store_id': 'ST-M03-SUB-03',
                'subscription_id': 'm03-subscription-03',
                'username': 'm03subscriber3',
                'full_name': 'M03 subscriber concurrent',
                'store_slug': 'm03-store-3',
                'store_name': 'M03 Store 3',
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
        patchBodies.add(jsonDecode(request.body) as Map<String, dynamic>);
        await releasePatches.future;
        return http.Response('{"ok":true}', 200);
      }
      return http.Response('{"ok":false}', 404);
    });

    m03UseWideView(tester);
    await http.runWithClient(() async {
      await tester.pumpWidget(m03App(const AdminSubscribersPage()));
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(
        tester.element(find.byType(AdminSubscribersPage)),
      );
      await tester.tap(find.byTooltip(tr.text('edit_subscriber')));
      await tester.pumpAndSettle();
      final save = find.widgetWithText(FilledButton, tr.text('save'));
      await tester.tap(save);
      await tester.pump();
      expect(patchBodies, hasLength(1));
      expect(tester.widget<FilledButton>(save).onPressed, isNotNull);

      await tester.tap(save);
      await tester.pump();
      expect(patchBodies, hasLength(2));
      expect(patchBodies[0]['accountId'], 'm03-subscriber-account-03');
      expect(patchBodies[1]['accountId'], patchBodies[0]['accountId']);

      releasePatches.complete();
      await tester.pumpAndSettle();
    }, () => client);
  });

  testWidgets('failed admin subscriber update keeps the original row visible',
      (tester) async {
    final fixture = await m03OpenWidgetFixture(tester);
    await AccountAuthCache.save(const AccountAuthCache(
      mode: 'admin',
      accountId: 'm03-admin-account',
      storeId: 'ST-M03-ADMIN',
      branchId: 'BR-M03-ADMIN',
      subscriptionStatus: 'active',
      adminToken: 'm03-admin-subscriber-edit-token',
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
                'account_id': 'm03-subscriber-account-04',
                'store_id': 'ST-M03-SUB-04',
                'subscription_id': 'm03-subscription-04',
                'username': 'm03subscriber4',
                'full_name': 'M03 subscriber stable',
                'store_slug': 'm03-store-4',
                'store_name': 'M03 Store 4',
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
        return http.Response(
          '{"ok":false,"message":"injected subscriber update failure"}',
          503,
        );
      }
      return http.Response('{"ok":false}', 404);
    });

    m03UseWideView(tester);
    await http.runWithClient(() async {
      await tester.pumpWidget(m03App(const AdminSubscribersPage()));
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(
        tester.element(find.byType(AdminSubscribersPage)),
      );
      await tester.tap(find.byTooltip(tr.text('edit_subscriber')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byWidgetPredicate(
          (widget) =>
              widget is TextField &&
              widget.decoration?.labelText == tr.text('full_name_note'),
        ),
        'M03 subscriber attempted update',
      );
      await tester.tap(find.widgetWithText(FilledButton, tr.text('save')));
      await tester.pumpAndSettle();

      expect(patchCount, 1);
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(find.text('injected subscriber update failure'), findsOneWidget);
      expect(find.text('M03 subscriber stable'), findsOneWidget);
      expect(find.text('M03 subscriber attempted update'), findsNothing);
    }, () => client);
  });
}
