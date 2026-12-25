import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/services/account_auth_service.dart';

void main() {
  test('AUX-023 replay sends the same reset intent without a request key',
      () async {
    final requests = <http.Request>[];
    var responseNumber = 0;
    final client = MockClient((request) async {
      requests.add(request);
      responseNumber += 1;
      return http.Response(
        jsonEncode(<String, Object?>{
          'ok': true,
          'resetCode': 'M03-RESET-REPLAY-$responseNumber',
        }),
        200,
        headers: const <String, String>{'content-type': 'application/json'},
      );
    });
    const subscriber = AdminSubscriber(
      accountId: 'm03-reset-replay-account',
      storeId: 'ST-M03-RESET-REPLAY',
      subscriptionId: 'm03-reset-replay-subscription',
      username: 'owner',
      fullName: 'M03 Reset Replay Owner',
      storeSlug: 'm03-reset-replay',
      storeName: 'M03 Reset Replay Store',
      plan: 'standard',
      subscriptionStatus: 'active',
      accountStatus: 'active',
      devicesLimit: 1,
      deviceCount: 1,
      directSyncEnabled: false,
    );

    final results = await http.runWithClient(() async {
      final service = AccountAuthService();
      final first = await service.createAdminPasswordReset(
        adminToken: 'm03-reset-replay-token',
        subscriber: subscriber,
        reason: 'repeat the same operator intent',
      );
      final replay = await service.createAdminPasswordReset(
        adminToken: 'm03-reset-replay-token',
        subscriber: subscriber,
        reason: 'repeat the same operator intent',
      );
      return <AccountAuthResult>[first, replay];
    }, () => client);

    expect(results.map((result) => result.ok), everyElement(isTrue));
    expect(results.map((result) => result.resetCode).toList(), <String>[
      'M03-RESET-REPLAY-1',
      'M03-RESET-REPLAY-2',
    ]);
    expect(requests, hasLength(2));
    expect(requests[0].method, 'POST');
    expect(requests[1].method, 'POST');
    expect(requests[0].headers['Idempotency-Key'], isNull);
    expect(requests[1].headers['Idempotency-Key'], isNull);
    expect(jsonDecode(requests[0].body), jsonDecode(requests[1].body));
  });
}
