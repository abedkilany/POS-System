import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/services/account_auth_service.dart';
import 'package:ventio/core/services/direct_control_plane_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/models/app_user.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M02-W1-SEC-003-FA-03 remote logout failure plus local key abort leaves cache and durable session split',
    () async {
      final store = await support.readyPhase5SqliteStore();
      await AccountAuthCache.save(const AccountAuthCache(
        mode: 'registered_local',
        accountId: 'm02-w1-logout-cross-boundary-account',
        storeId: 'ST-LOGOUTCROSS01',
        branchId: 'BR-LOGOUTCROSS01',
        subscriptionStatus: 'trial',
        accountToken: 'm02-w1-cross-boundary-token',
        refreshToken: 'm02-w1-cross-boundary-refresh',
      ));
      const userId = 'm02-w1-logout-cross-boundary-user';
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: userId,
          fullName: 'Cross boundary logout user',
          username: 'm02-w1-logout-cross-boundary-user',
          passwordHash: '',
          roleId: 'admin',
        ),
        currentRole: 'admin',
        permissions: const <String>{},
        rememberLogin: true,
      );
      final database = SqliteMigrationManager.database!;
      const trigger = 'audit_m02_w1_reject_cross_boundary_logout_key';
      await database.customStatement('''
        CREATE TRIGGER $trigger
        BEFORE INSERT ON settings
        WHEN NEW.key = 'active_user_v1' AND NEW.value = ''
        BEGIN
          SELECT RAISE(ABORT, 'injected cross-boundary logout key failure');
        END;
      ''');
      var logoutRequests = 0;
      final client = MockClient((request) async {
        logoutRequests += 1;
        expect(request.method, 'POST');
        expect(request.url.path, '/api/auth/logout');
        throw http.ClientException('Injected control-plane logout failure.');
      });
      addTearDown(client.close);
      await const VpsControlPlaneSettings(
        enabled: true,
        apiBaseUrl: 'https://w1-logout-cross-boundary.invalid',
      ).save();

      try {
        await expectLater(
          http.runWithClient(store.security.logout, () => client),
          throwsA(anything),
        );

        final durableActiveUser = await database.customSelect(
          'SELECT value FROM settings WHERE key = ?',
          variables: const <Variable<Object>>[
            Variable<String>('active_user_v1'),
          ],
        ).getSingle();
        final durableRememberLogin = await database.customSelect(
          'SELECT value FROM settings WHERE key = ?',
          variables: const <Variable<Object>>[
            Variable<String>('remember_login_v1'),
          ],
        ).getSingle();

        expect(logoutRequests, 1);
        expect(AccountAuthCache.load(), isNull);
        expect(store.security.activeUser, isNull);
        expect(store.security.rememberLogin, isFalse);
        expect(durableActiveUser.read<String>('value'), userId);
        expect(durableRememberLogin.read<String>('value'), 'true');
      } finally {
        await database.customStatement('DROP TRIGGER IF EXISTS $trigger');
      }
    },
  );
}
