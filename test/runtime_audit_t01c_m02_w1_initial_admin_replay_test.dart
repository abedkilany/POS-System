import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/data/app_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'AUD-T01C-M02-W1-SEC-001-RI-01 repeated exact initial admin request is rejected without a second account',
    () async {
      SharedPreferences.setMockInitialValues(const <String, Object>{});
      await LocalDatabaseService.resetForTesting();
      LocalDatabaseService.useInMemoryStoreForTesting(const <String, String>{});
      final store = AppStore();

      try {
        await store.runtime.initialize();
        expect(store.security.needsInitialAdminSetup, isTrue);

        await store.security.completeInitialAdminSetup(
          fullName: 'Replay Owner',
          username: 'replay_owner',
          password: 'ReplayOwnerPass123',
        );
        final firstIdentity = store.runtime.identity;
        final firstUsers = List.of(store.security.users);
        final firstActiveUser = store.security.activeUser;

        await expectLater(
          store.security.completeInitialAdminSetup(
            fullName: 'Replay Owner',
            username: 'replay_owner',
            password: 'ReplayOwnerPass123',
          ),
          throwsStateError,
        );

        expect(store.runtime.identity, firstIdentity);
        expect(store.security.users, firstUsers);
        expect(store.security.activeUser, firstActiveUser);
        expect(
          store.security.users.where((user) => user.username == 'replay_owner'),
          hasLength(1),
        );
      } finally {
        await store.runtime.prepareForShutdown();
        store.dispose();
        await LocalDatabaseService.resetForTesting();
      }
    },
  );
}
