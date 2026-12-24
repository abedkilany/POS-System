import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/account_auth_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/app_user.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test('M02-W1 logout remains inactive after SQLite and AppStore reopen', () async {
    final store = await support.readyPhase5SqliteStore();
    await AccountAuthCache.clear();
    const userId = 'm02-w1-logout-restart-user';
    await store.security.applySessionUser(
      activeUser: const AppUser(
        id: userId,
        fullName: 'Logout restart user',
        username: 'm02-w1-logout-restart-user',
        passwordHash: '',
        roleId: 'admin',
      ),
      currentRole: 'Logout restart user',
      permissions: const <String>{},
      rememberLogin: true,
    );
    await store.security.logout();
    expect(store.security.activeUser, isNull);
    expect(store.security.rememberLogin, isFalse);

    await support.shutdownPhase5SqliteStoreForTesting();
    final status = await SqliteMigrationManager.initializeFromExistingSqliteIfValidated();
    expect(status.sqliteFoundationReady, isTrue);
    await LocalDatabaseService.useSqliteDatabaseForTesting(
      SqliteMigrationManager.database!,
    );
    await LocalDatabaseService.initialize();
    final restarted = AppStore();
    addTearDown(() async {
      await restarted.runtime.prepareForShutdown();
      restarted.dispose();
    });
    await restarted.runtime.initialize(hydrateHeavyData: false);

    expect(restarted.security.activeUser, isNull);
    expect(restarted.security.rememberLogin, isFalse);
    expect(LocalDatabaseService.getString('active_user_v1'), isEmpty);
    expect(LocalDatabaseService.getString('remember_login_v1'), 'false');
  });
}
