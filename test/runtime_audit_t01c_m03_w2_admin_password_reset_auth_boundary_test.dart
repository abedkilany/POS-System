import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:ventio/core/services/account_auth_service.dart';

void main() {
  test(
    'M03 subscriber password reset rejects a missing admin token before HTTP',
    () async {
      var requestCount = 0;
      final service = AccountAuthService(
        client: MockClient((_) async {
          requestCount += 1;
          throw StateError('A request must not be sent without admin access.');
        }),
      );
      const subscriber = AdminSubscriber(
        accountId: 'm03-w2-no-admin-token-account',
        storeId: 'ST-M03-NO-ADMIN-TOKEN',
        subscriptionId: 'm03-w2-no-admin-token-subscription',
        username: 'owner',
        fullName: 'Store Owner',
        storeSlug: 'm03-no-admin-token',
        storeName: 'M03 No Admin Token',
        plan: 'standard',
        subscriptionStatus: 'active',
        accountStatus: 'active',
        devicesLimit: 2,
        deviceCount: 1,
        directSyncEnabled: false,
      );

      final result = await service.createAdminPasswordReset(
        adminToken: '  ',
        subscriber: subscriber,
        reason: 'owner requested recovery',
      );

      expect(result.ok, isFalse);
      expect(result.message, 'Please sign in again as admin@ventio.');
      expect(requestCount, 0);
    },
  );
}
