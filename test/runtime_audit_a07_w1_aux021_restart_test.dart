import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/account_auth_service.dart';
import 'package:ventio/features/admin/admin_subscribers_page.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'R17-A07-W1-03 edited subscriber is read after fresh service and database reopen',
    (tester) async {
      m03UseWideView(tester);
      await m03OpenWidgetFixture(tester);
      final directory = await Directory.systemTemp.createTemp(
        'r17-a07-w1-subscriber-restart-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final backendFile = File('${directory.path}/admin-service.sqlite');
      var backend = sqlite3.open(backendFile.path);
      addTearDown(backend.close);
      backend.execute('''
        CREATE TABLE subscribers (
          account_id TEXT PRIMARY KEY,
          full_name TEXT NOT NULL
        )
      ''');
      backend.execute(
        'INSERT INTO subscribers (account_id, full_name) VALUES (?, ?)',
        <Object?>['audit-restart-account', 'Before restart'],
      );
      final patchRequests = <http.Request>[];

      http.Response respond(http.Request request) {
        if (request.method == 'GET' &&
            request.url.path == '/api/admin/subscribers') {
          final row = backend.select(
            'SELECT full_name FROM subscribers WHERE account_id = ?',
            <Object?>['audit-restart-account'],
          ).single;
          return http.Response(
            jsonEncode(<String, dynamic>{
              'ok': true,
              'subscribers': <Map<String, dynamic>>[
                <String, dynamic>{
                  'accountId': 'audit-restart-account',
                  'storeId': 'ST-AUDIT-RESTART',
                  'subscriptionId': 'audit-restart-subscription',
                  'username': 'owner',
                  'fullName': row['full_name'],
                  'storeSlug': 'restart-store',
                  'storeName': 'Restart Store',
                  'plan': 'trial',
                  'subscriptionStatus': 'trial',
                  'accountStatus': 'active',
                  'devicesLimit': 2,
                  'deviceCount': 1,
                  'directSyncEnabled': false,
                },
              ],
            }),
            200,
            headers: const <String, String>{
              'content-type': 'application/json',
            },
          );
        }
        if (request.method == 'PATCH' &&
            request.url.path == '/api/admin/subscribers') {
          patchRequests.add(request);
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          backend.execute(
            'UPDATE subscribers SET full_name = ? WHERE account_id = ?',
            <Object?>[body['fullName'], body['accountId']],
          );
          return http.Response(
            '{"ok":true,"message":"updated"}',
            200,
            headers: const <String, String>{
              'content-type': 'application/json',
            },
          );
        }
        return http.Response('unexpected request', 500);
      }

      AccountAuthService service() => AccountAuthService(
            client: MockClient((request) async => respond(request)),
          );

      await AccountAuthCache.save(const AccountAuthCache(
        mode: 'admin',
        accountId: 'audit-admin',
        storeId: 'ST-AUDIT-ADMIN',
        branchId: '',
        subscriptionStatus: 'active',
        adminToken: 'audit-admin-token',
      ));
      await tester.pumpWidget(
        m03App(AdminSubscribersPage(service: service())),
      );
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(
        tester.element(find.byType(AdminSubscribersPage)),
      );
      expect(find.text('Before restart'), findsOneWidget);
      await tester.tap(find.byTooltip(tr.text('edit_subscriber')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byWidgetPredicate(
          (widget) =>
              widget is TextField &&
              widget.decoration?.labelText == tr.text('full_name_note'),
        ),
        'Persisted subscriber name',
      );
      await tester.tap(find.widgetWithText(FilledButton, tr.text('save')));
      await tester.pumpAndSettle();
      expect(patchRequests, hasLength(1));
      expect(find.text('Persisted subscriber name'), findsOneWidget);

      await tester.pumpWidget(m03App(const SizedBox.shrink()));
      await tester.pumpAndSettle();
      backend.close();
      backend = sqlite3.open(backendFile.path);
      await tester.pumpWidget(
        m03App(AdminSubscribersPage(service: service())),
      );
      await tester.pumpAndSettle();

      expect(find.text('Persisted subscriber name'), findsOneWidget);
      expect(find.text('Before restart'), findsNothing);
      expect(patchRequests, hasLength(1));
    },
  );
}
