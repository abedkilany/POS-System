import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/account_auth_service.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test('M02-W1 logout clears active local user and protected actions', () async {
    final store = await support.readyPhase5SqliteStore();
    await AccountAuthCache.clear();
    const userId = 'm02-w1-normal-logout-user';
    const permissions = {AppPermission.salesCreate};
    await store.security.applySessionUser(
      activeUser: const AppUser(
        id: userId,
        fullName: 'Normal logout user',
        username: 'm02-w1-normal-logout-user',
        passwordHash: '',
        roleId: 'm02-w1-normal-logout-user',
        extraPermissions: permissions,
      ),
      currentRole: 'Normal logout user',
      permissions: permissions,
      rememberLogin: true,
    );
    expect(store.security.activeUser?.id, userId);
    expect(store.security.hasPermission(AppPermission.salesCreate), isTrue);

    await store.security.logout();

    expect(store.security.activeUser, isNull);
    expect(store.security.hasPermission(AppPermission.salesCreate), isFalse);
  });
}
