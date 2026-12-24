import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/account_auth_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/app_user.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test('M02-W1 concurrent local logout requests clear one session', () async {
    final store = await support.readyPhase5SqliteStore();
    await AccountAuthCache.clear();
    const userId = 'm02-w1-concurrent-logout-user';
    await store.security.applySessionUser(
      activeUser: const AppUser(
        id: userId,
        fullName: 'Concurrent logout user',
        username: 'm02-w1-concurrent-logout-user',
        passwordHash: '',
        roleId: 'admin',
      ),
      currentRole: 'Concurrent logout user',
      permissions: const <String>{},
      rememberLogin: true,
    );
    expect(LocalDatabaseService.getString('active_user_v1'), userId);
    expect(LocalDatabaseService.getString('remember_login_v1'), 'true');

    await Future.wait<void>([
      store.security.logout(),
      store.security.logout(),
    ]);

    expect(store.security.activeUser, isNull);
    expect(store.security.rememberLogin, isFalse);
    expect(LocalDatabaseService.getString('active_user_v1'), isEmpty);
    expect(LocalDatabaseService.getString('remember_login_v1'), 'false');
  });
}
