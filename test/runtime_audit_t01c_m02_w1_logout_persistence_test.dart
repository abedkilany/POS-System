import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/account_auth_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test('M02-W1 logout clears persisted active session and remember flag', () async {
    final store = await support.readyPhase5SqliteStore();
    await AccountAuthCache.clear();
    const userId = 'm02-w1-logout-persisted-user';
    await store.security.applySessionUser(
      activeUser: const AppUser(
        id: userId,
        fullName: 'Logout persistence user',
        username: 'm02-w1-logout-persisted-user',
        passwordHash: '',
        roleId: 'm02-w1-logout-persisted-user',
      ),
      currentRole: 'Logout persistence user',
      permissions: const <String>{},
      rememberLogin: true,
    );
    expect(LocalDatabaseService.getString('active_user_v1'), userId);
    expect(LocalDatabaseService.getString('remember_login_v1'), 'true');

    await store.security.logout();

    expect(store.security.activeUser, isNull);
    expect(store.security.rememberLogin, isFalse);
    expect(LocalDatabaseService.getString('active_user_v1'), isEmpty);
    expect(LocalDatabaseService.getString('remember_login_v1'), 'false');
  });
}
