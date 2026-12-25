import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/services/account_auth_service.dart';
import 'package:ventio/core/services/direct_control_plane_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/app_user.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M02-W1-SEC-003-FA-02 remote logout transport failure still clears local session',
    () async {
      final store = await support.readyPhase5SqliteStore();
      await AccountAuthCache.save(const AccountAuthCache(
        mode: 'registered_local',
        accountId: 'm02-w1-logout-remote-failure-account',
        storeId: 'ST-LOGOUT-REMOTE-FAILURE01',
        branchId: 'BR-LOGOUT-REMOTE-FAILURE01',
        subscriptionStatus: 'trial',
        accountToken: 'm02-w1-account-token',
        refreshToken: 'm02-w1-refresh-token',
      ));
      const userId = 'm02-w1-logout-remote-failure-user';
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: userId,
          fullName: 'Remote failure logout user',
          username: 'm02-w1-logout-remote-failure-user',
          passwordHash: '',
          roleId: 'admin',
        ),
        currentRole: 'admin',
        permissions: const <String>{},
        rememberLogin: true,
      );
      final database = SqliteMigrationManager.database!;
      final initialSyncEvents = store.sync.changes.length;
      final initialPendingSyncCount = (await database.customSelect(
        'SELECT COUNT(*) AS row_count FROM pending_sync_changes',
      ).getSingle())
          .read<int>('row_count');

      var logoutRequests = 0;
      final client = MockClient((request) async {
        logoutRequests += 1;
        expect(request.method, 'POST');
        expect(request.url.path, '/api/auth/logout');
        throw http.ClientException('Injected control-plane network failure.');
      });
      addTearDown(client.close);
      await const VpsControlPlaneSettings(
        enabled: true,
        apiBaseUrl: 'https://w1-logout-transport-failure.invalid',
      ).save();

      await http.runWithClient(store.security.logout, () => client);

      expect(logoutRequests, 1);
      expect(store.security.activeUser, isNull);
      expect(store.security.rememberLogin, isFalse);
      expect(AccountAuthCache.load(), isNull);
      expect(LocalDatabaseService.getString('active_user_v1'), isEmpty);
      expect(LocalDatabaseService.getString('remember_login_v1'), 'false');
      final durableUsers = await BusinessSqliteStore.readUsers(database);
      expect(durableUsers.any((user) => user.id == userId), isTrue);
      expect(store.sync.changes, hasLength(initialSyncEvents));
      final pendingSyncRows = await database.customSelect(
        'SELECT COUNT(*) AS row_count FROM pending_sync_changes',
      ).getSingle();
      expect(pendingSyncRows.read<int>('row_count'), initialPendingSyncCount);
    },
  );
}
