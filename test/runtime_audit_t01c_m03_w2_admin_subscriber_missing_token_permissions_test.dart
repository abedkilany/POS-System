import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/services/account_auth_service.dart';
import 'package:ventio/features/admin/admin_subscribers_page.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  testWidgets(
    'M03 subscriber page without an admin token sends no list request',
    (tester) async {
      m03UseWideView(tester);
      await m03OpenWidgetFixture(tester);
      expect(AccountAuthCache.load(), isNull);

      final requests = <http.Request>[];
      final client = MockClient((request) async {
        requests.add(request);
        return http.Response('{"ok":false,"error":"unexpected request"}', 404);
      });
      addTearDown(client.close);

      await http.runWithClient(() async {
        await tester.pumpWidget(m03App(const AdminSubscribersPage()));
        await tester.pumpAndSettle();

        expect(find.text('Please sign in again as admin@ventio.'),
            findsOneWidget);
        expect(find.byType(ListTile), findsNothing);
      }, () => client);

      expect(requests, isEmpty);
    },
  );
}
