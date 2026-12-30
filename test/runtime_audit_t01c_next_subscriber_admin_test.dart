import 'dart:io';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/account_auth_service.dart';
import 'package:ventio/features/admin/admin_subscribers_page.dart';
import 'package:ventio/features/admin/admin_mutation_intent_store.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

Map<String, dynamic> _subscriber({String fullName = 'Store Owner'}) =>
    <String, dynamic>{
      'accountId': 'A02-T01C-SUBSCRIBER',
      'storeId': 'ST-A02-T01C',
      'subscriptionId': 'A02-T01C-SUBSCRIPTION',
      'username': 'owner',
      'fullName': fullName,
      'storeSlug': 'a02-subscriber',
      'storeName': 'A02 Subscriber Store',
      'plan': 'trial',
      'subscriptionStatus': 'trial',
      'accountStatus': 'active',
      'devicesLimit': 2,
      'deviceCount': 1,
      'directSyncEnabled': false,
    };

http.Response _subscriberList({String? fullName}) => http.Response(
      jsonEncode(<String, dynamic>{
        'ok': true,
        'subscribers': fullName == null
            ? <Map<String, dynamic>>[]
            : <Map<String, dynamic>>[_subscriber(fullName: fullName)],
      }),
      200,
      headers: const <String, String>{'content-type': 'application/json'},
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('admin request intent survives page reopen in authenticated scope', () async {
    SharedPreferences.setMockInitialValues(const <String, Object>{});
    const payload = <String, Object?>{
      'accountId': 'A02-T01C-SUBSCRIBER',
      'fullName': 'Owner edit',
    };
    final fingerprint = AdminMutationIntentStore.fingerprintFor(payload);
    final first = await AdminMutationIntentStore.requestId(
      adminAccountId: 'A02-T01C-ADMIN',
      operation: 'subscriber_edit',
      targetAccountId: 'A02-T01C-SUBSCRIBER',
      payloadFingerprint: fingerprint,
    );
    final afterPageReopen = await AdminMutationIntentStore.requestId(
      adminAccountId: 'A02-T01C-ADMIN',
      operation: 'subscriber_edit',
      targetAccountId: 'A02-T01C-SUBSCRIBER',
      payloadFingerprint: fingerprint,
    );
    expect(afterPageReopen, first);

    final otherActor = await AdminMutationIntentStore.requestId(
      adminAccountId: 'A02-T01C-OTHER-ADMIN',
      operation: 'subscriber_edit',
      targetAccountId: 'A02-T01C-SUBSCRIBER',
      payloadFingerprint: fingerprint,
    );
    expect(otherActor, isNot(first));
    final otherIntent = await AdminMutationIntentStore.requestId(
      adminAccountId: 'A02-T01C-ADMIN',
      operation: 'subscriber_edit',
      targetAccountId: 'A02-T01C-SUBSCRIBER',
      payloadFingerprint: AdminMutationIntentStore.fingerprintFor(
        const <String, Object?>{
          'accountId': 'A02-T01C-SUBSCRIBER',
          'fullName': 'Separate edit',
        },
      ),
    );
    expect(otherIntent, isNot(first));
    final preferences = await SharedPreferences.getInstance();
    expect(preferences.getKeys().every((key) =>
        !key.contains('A02-T01C-ADMIN') &&
        !key.contains('A02-T01C-SUBSCRIBER')), isTrue);
    expect(preferences.getKeys().map(preferences.getString).whereType<String>(),
        everyElement(startsWith('adm-')));
  });

  test('AUX-021/022/023 routes bind durable receipts to the real admin action', () {
    final subscriberRoute = File('server_api/admin/subscribers.js').readAsStringSync();
    final resetRoute = File('server_api/admin/password-reset.js').readAsStringSync();
    final receiptService =
        File('server_api/admin/admin_request_receipts.js').readAsStringSync();

    for (final operation in <String>[
      'subscriber_edit',
      'subscriber_delete',
      'subscriber_password_reset',
    ]) {
      final route = operation == 'subscriber_password_reset'
          ? resetRoute
          : subscriberRoute;
      expect(route, contains("operation: '$operation'"));
      expect(route, contains('requestId: body.requestId'));
      expect(route, contains('payloadFingerprint:'));
      expect(route, contains('runAdminRequestReceipt('));
    }
    expect(receiptService, contains('create table if not exists admin_mutation_receipts'));
    expect(receiptService, contains('primary key (admin_account_id, operation, request_id)'));
    expect(receiptService, contains('await withTransaction(async (client) =>'));
    expect(receiptService, contains('on conflict (admin_account_id, operation, request_id) do nothing'));
    expect(receiptService, contains("payload_fingerprint !== payloadFingerprint"));
    expect(receiptService, contains('replayed: true'));
    expect(subscriberRoute, contains('return await listSubscribers(res)'));
    expect(subscriberRoute, contains('return await updateSubscriber(req, res, admin)'));
    expect(subscriberRoute, contains('return await deleteSubscriber(req, res, admin)'));
    expect(resetRoute, contains('const result = await runAdminRequestReceipt('));
  });

  testWidgets('same subscriber edit payload can be retried after an ambiguous transport response', (tester) async {
    m03UseWideView(tester);
    await m03OpenWidgetFixture(tester);
    final patchBodies = <String>[];
    var fullName = 'Store Owner';
    var getRequests = 0;
    final service = AccountAuthService(
      client: MockClient((request) async {
        if (request.method == 'GET' && request.url.path == '/api/admin/subscribers') {
          getRequests += 1;
          return _subscriberList(fullName: fullName);
        }
        if (request.method == 'PATCH' && request.url.path == '/api/admin/subscribers') {
          patchBodies.add(request.body);
          if (patchBodies.length == 1) {
            // The controlled receiver may have committed before the response was lost.
            fullName = (jsonDecode(request.body) as Map<String, dynamic>)['fullName'] as String;
            throw http.ClientException('response lost after receiver commit');
          }
          return http.Response(
            '{"ok":true,"message":"Subscriber updated."}',
            200,
            headers: const <String, String>{'content-type': 'application/json'},
          );
        }
        return http.Response('unexpected request', 500);
      }),
    );
    await AccountAuthCache.save(const AccountAuthCache(
      mode: 'admin',
      accountId: 'A02-T01C-ADMIN',
      storeId: 'ST-A02-ADMIN',
      branchId: '',
      subscriptionStatus: 'active',
      adminToken: 'a02-admin-token',
    ));

    await tester.pumpWidget(m03App(AdminSubscribersPage(service: service)));
    await tester.pumpAndSettle();
    final tr = AppLocalizations.of(
      tester.element(find.byType(AdminSubscribersPage)),
    );
    await tester.tap(find.byTooltip(tr.text('edit_subscriber')));
    await tester.pumpAndSettle();
    final fullNameField = find.byWidgetPredicate(
      (widget) => widget is TextField &&
          widget.decoration?.labelText == tr.text('full_name_note'),
    );
    await tester.enterText(fullNameField, 'Committed Despite Lost Response');
    final save = find.widgetWithText(FilledButton, tr.text('save'));

    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(patchBodies, hasLength(1));
    expect(tester.widget<TextField>(fullNameField).controller!.text,
        'Committed Despite Lost Response');
    expect(find.byType(AlertDialog), findsOneWidget);

    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(patchBodies, hasLength(2));
    expect(patchBodies[1], patchBodies[0],
        reason: 'an unchanged retry uses the same canonical payload key at the API');
    final firstPatch = jsonDecode(patchBodies[0]) as Map<String, dynamic>;
    final replayedPatch = jsonDecode(patchBodies[1]) as Map<String, dynamic>;
    expect(firstPatch['requestId'], isA<String>());
    expect((firstPatch['requestId'] as String).trim(), isNotEmpty);
    expect(replayedPatch['requestId'], firstPatch['requestId']);
    expect(find.byType(AlertDialog), findsNothing);
    expect(getRequests, 2, reason: 'the page performs a fresh read after the retry succeeds');
  });

  testWidgets('subscriber delete ambiguity triggers a fresh admin read before the page reports state', (tester) async {
    m03UseWideView(tester);
    await m03OpenWidgetFixture(tester);
    var deleted = false;
    var deleteRequests = 0;
    var getRequests = 0;
    final service = AccountAuthService(
      client: MockClient((request) async {
        if (request.method == 'GET' && request.url.path == '/api/admin/subscribers') {
          getRequests += 1;
          return _subscriberList(fullName: deleted ? null : 'Store Owner');
        }
        if (request.method == 'DELETE' && request.url.path == '/api/admin/subscribers') {
          deleteRequests += 1;
          deleted = true;
          throw http.ClientException('delete response lost after receiver commit');
        }
        return http.Response('unexpected request', 500);
      }),
    );
    await AccountAuthCache.save(const AccountAuthCache(
      mode: 'admin',
      accountId: 'A02-T01C-ADMIN',
      storeId: 'ST-A02-ADMIN',
      branchId: '',
      subscriptionStatus: 'active',
      adminToken: 'a02-admin-token',
    ));

    await tester.pumpWidget(m03App(AdminSubscribersPage(service: service)));
    await tester.pumpAndSettle();
    final tr = AppLocalizations.of(
      tester.element(find.byType(AdminSubscribersPage)),
    );
    expect(find.text('owner@a02-subscriber'), findsOneWidget);
    await tester.tap(find.byTooltip(tr.text('delete_subscriber')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(tr.text('delete')));
    await tester.pumpAndSettle();

    expect(deleteRequests, 1);
    expect(find.text('owner@a02-subscriber'), findsNothing,
        reason: 'the fresh server-backed GET is the independent route readback');
    expect(getRequests, 2);
    expect(find.textContaining('Delete result could not be confirmed:'), findsOneWidget);
  });

  testWidgets('reset issuance ambiguity does not display or claim a reset code', (tester) async {
    m03UseWideView(tester);
    await m03OpenWidgetFixture(tester);
    final resetBodies = <String>[];
    final service = AccountAuthService(
      client: MockClient((request) async {
        if (request.method == 'GET' && request.url.path == '/api/admin/subscribers') {
          return _subscriberList(fullName: 'Store Owner');
        }
        if (request.method == 'POST' && request.url.path == '/api/admin/password-reset') {
          resetBodies.add(request.body);
          throw http.ClientException('reset response lost after receiver commit');
        }
        return http.Response('unexpected request', 500);
      }),
    );
    await AccountAuthCache.save(const AccountAuthCache(
      mode: 'admin',
      accountId: 'A02-T01C-ADMIN',
      storeId: 'ST-A02-ADMIN',
      branchId: '',
      subscriptionStatus: 'active',
      adminToken: 'a02-admin-token',
    ));

    await tester.pumpWidget(m03App(AdminSubscribersPage(service: service)));
    await tester.pumpAndSettle();
    final tr = AppLocalizations.of(
      tester.element(find.byType(AdminSubscribersPage)),
    );
    await tester.tap(find.byTooltip(tr.text('issue_password_reset')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, tr.text('issue_password_reset')));
    await tester.pumpAndSettle();

    expect(resetBodies, hasLength(1));
    final firstReset = jsonDecode(resetBodies.single) as Map<String, dynamic>;
    expect(firstReset['requestId'], isA<String>());
    expect((firstReset['requestId'] as String).trim(), isNotEmpty);
    expect(find.textContaining('Reset request result could not be confirmed:'), findsOneWidget);
    expect(find.byType(SelectableText), findsNothing);

    await tester.tap(
      find.widgetWithText(FilledButton, tr.text('issue_password_reset')),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.widgetWithText(FilledButton, tr.text('issue_password_reset')),
    );
    await tester.pumpAndSettle();
    expect(resetBodies, hasLength(2));
    final replayedReset = jsonDecode(resetBodies[1]) as Map<String, dynamic>;
    expect(replayedReset['requestId'], firstReset['requestId']);
    expect(find.byType(SelectableText), findsNothing);
  });
}
