import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/services/app_logging_service.dart';
import 'package:ventio/core/services/account_auth_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';

import 'helpers/dart_library_source.dart';
import 'phase5_manufacturing_transfer_test.dart' as support;

Future<String?> _sqliteLocalValue(String key) async {
  final rows = await SqliteMigrationManager.database!.customSelect(
    'SELECT value FROM local_key_values WHERE key = ?',
    variables: <Variable<Object>>[Variable<String>(key)],
  ).get();
  return rows.isEmpty ? null : rows.single.data['value'] as String?;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'AUD-T01C-NEXT-A03-SEC-003-FA-01 failed marker pair keeps session published',
    () async {
      final store = await support.readyPhase5SqliteStore();
      final database = SqliteMigrationManager.database!;
      // Seed only the locally cached admin token: this checks local cache
      // cleanup without dispatching a control-plane logout request.
      await AccountAuthCache.save(
        const AccountAuthCache(
          mode: 'registered_local',
          accountId: 'acct-r17-logout',
          storeId: 'ST-R17LOGOUT',
          branchId: 'BR-R17LOGOUT',
          subscriptionStatus: 'trial',
          adminToken: 'local-admin-token-r17',
        ),
      );
      final userBefore = store.security.activeUser;
      final activeMarkerBefore =
          LocalDatabaseService.getString('active_user_v1');
      final rememberMarkerBefore =
          LocalDatabaseService.getString('remember_login_v1');
      final durableActiveMarkerBefore =
          await _sqliteLocalValue('active_user_v1');
      final durableRememberMarkerBefore =
          await _sqliteLocalValue('remember_login_v1');
      var notificationCount = 0;
      void listener() => notificationCount++;
      store.addListener(listener);
      addTearDown(() async {
        store.removeListener(listener);
        await support.shutdownPhase5SqliteStoreForTesting();
      });

      await database.customStatement('''
        CREATE TEMP TRIGGER r17_a03_w3_reject_logout_remember_marker
        BEFORE INSERT ON local_key_values
        WHEN NEW.key = 'remember_login_v1' AND NEW.value = 'false'
        BEGIN
          SELECT RAISE(ABORT, 'injected T01C NEXT A03 logout marker failure');
        END
      ''');
      try {
        await expectLater(
          store.security.logout(),
          throwsA(
            predicate<Object>(
              (error) => error
                  .toString()
                  .contains('injected T01C NEXT A03 logout marker failure'),
            ),
          ),
        );

        expect(store.security.activeUser?.id, userBefore?.id);
        expect(store.security.rememberLogin, isTrue);
        expect(
          LocalDatabaseService.getString('active_user_v1'),
          activeMarkerBefore,
        );
        expect(
          LocalDatabaseService.getString('remember_login_v1'),
          rememberMarkerBefore,
        );
        expect(
          await _sqliteLocalValue('active_user_v1'),
          durableActiveMarkerBefore,
        );
        expect(
          await _sqliteLocalValue('remember_login_v1'),
          durableRememberMarkerBefore,
        );
        expect(AccountAuthCache.load()?.adminToken, 'local-admin-token-r17');
        expect(
          LocalDatabaseService.getSecureString('account_auth_admin_token_v1'),
          'local-admin-token-r17',
        );
        expect(notificationCount, 0);
      } finally {
        await database.customStatement(
          'DROP TRIGGER IF EXISTS r17_a03_w3_reject_logout_remember_marker',
        );
      }

      await store.security.logout();
      expect(store.security.activeUser, isNull);
      expect(store.security.rememberLogin, isFalse);
      expect(LocalDatabaseService.getString('active_user_v1'), '');
      expect(LocalDatabaseService.getString('remember_login_v1'), 'false');
      expect(await _sqliteLocalValue('active_user_v1'), '');
      expect(await _sqliteLocalValue('remember_login_v1'), 'false');
      expect(AccountAuthCache.load(), isNull);
      expect(
        LocalDatabaseService.getSecureString('account_auth_admin_token_v1'),
        isNull,
      );
      expect(notificationCount, 1);
    },
  );

  test(
    'AUD-T01C-NEXT-A03-SEC-003-FA-02 secure token delete failure restores logout preimage',
    () async {
      final store = await support.readyPhase5SqliteStore();
      addTearDown(support.shutdownPhase5SqliteStoreForTesting);
      await const VpsControlPlaneSettings(
        enabled: true,
        apiBaseUrl: 'https://logout.invalid',
      ).save();
      await AccountAuthCache.save(
        const AccountAuthCache(
          mode: 'login',
          accountId: 'audit-logout-secure-fault',
          storeId: 'ST-PHASE5',
          branchId: 'BR-PHASE5',
          subscriptionStatus: 'active',
          adminToken: 'logout-admin-token',
          accountToken: 'logout-account-token',
          refreshToken: 'logout-refresh-token',
        ),
      );
      const secureStorageChannel =
          MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
      final secure = <String, String>{
        'account_auth_admin_token_v1':
            (await LocalDatabaseService.readSecureStringStrict(
              'account_auth_admin_token_v1',
            ))!,
        'account_auth_account_token_v1':
            (await LocalDatabaseService.readSecureStringStrict(
              'account_auth_account_token_v1',
            ))!,
        'account_auth_refresh_token_v1':
            (await LocalDatabaseService.readSecureStringStrict(
              'account_auth_refresh_token_v1',
            ))!,
      };
      var rejectAccountDelete = true;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(secureStorageChannel, (call) async {
        final key = call.arguments['key'] as String;
        switch (call.method) {
          case 'read':
            return secure[key];
          case 'write':
            secure[key] = call.arguments['value'] as String? ?? '';
            return null;
          case 'delete':
            if (key == 'account_auth_account_token_v1' &&
                rejectAccountDelete) {
              rejectAccountDelete = false;
              throw PlatformException(
                code: 'injected_secure_delete_failure',
              );
            }
            secure.remove(key);
            return null;
          case 'containsKey':
            return secure.containsKey(key);
          case 'readAll':
            return secure;
          case 'deleteAll':
            secure.clear();
            return null;
          default:
            return null;
        }
      });

      final userBefore = store.security.activeUser;
      final activeMarkerBefore =
          LocalDatabaseService.getString('active_user_v1');
      final rememberMarkerBefore =
          LocalDatabaseService.getString('remember_login_v1');
      final durableActiveMarkerBefore =
          await _sqliteLocalValue('active_user_v1');
      final durableRememberMarkerBefore =
          await _sqliteLocalValue('remember_login_v1');
      final cacheBefore = LocalDatabaseService.getString(AccountAuthCache.key);
      final secureBefore = Map<String, String>.of(secure);
      var notificationCount = 0;
      void listener() => notificationCount++;
      store.addListener(listener);
      addTearDown(() => store.removeListener(listener));

      await http.runWithClient(() async {
        await expectLater(
          store.security.logout(),
          throwsA(
            predicate<Object>(
              (error) => error.toString().contains(
                'injected_secure_delete_failure',
              ),
            ),
          ),
        );
      }, () => MockClient((_) async => http.Response('{"ok":true}', 200)));

      expect(store.security.activeUser?.id, userBefore?.id);
      expect(LocalDatabaseService.getString('active_user_v1'), activeMarkerBefore);
      expect(
        LocalDatabaseService.getString('remember_login_v1'),
        rememberMarkerBefore,
      );
      expect(await _sqliteLocalValue('active_user_v1'), durableActiveMarkerBefore);
      expect(
        await _sqliteLocalValue('remember_login_v1'),
        durableRememberMarkerBefore,
      );
      expect(LocalDatabaseService.getString(AccountAuthCache.key), cacheBefore);
      expect(secure, secureBefore);
      expect(AccountAuthCache.load()?.accountToken, 'logout-account-token');
      expect(notificationCount, 0);

      await http.runWithClient(() async {
        await store.security.logout();
      }, () => MockClient((_) async => http.Response('{"ok":true}', 200)));
      await AppLogger.flushPending();
      expect(store.security.activeUser, isNull);
      expect(await _sqliteLocalValue('active_user_v1'), '');
      expect(await _sqliteLocalValue('remember_login_v1'), 'false');
      expect(AccountAuthCache.load(), isNull);
      expect(secure, isEmpty);
      expect(notificationCount, 1);
    },
  );

  test('AUD-T01C-NEXT-A03-SEC-003 remote logout failure is logged then local commit publishes',
      () {
    final source = readDartLibrarySource(
      'lib/data/app_store_identity_users_authentication.dart',
    );
    final logout = extractDartMethodSource(source, 'Future<void> logout() async');
    final catchBlock = logout.indexOf('catch (error)');
    final warning = logout.indexOf('AppLogger.warning', catchBlock);
    final markerCommit = logout.indexOf('setScalarStringsAtomically');
    final publication = logout.indexOf('_activeUser = null');
    final notify = logout.indexOf('notifyListeners()');

    expect(catchBlock, greaterThanOrEqualTo(0));
    expect(warning, greaterThan(catchBlock));
    expect(logout, contains('Remote sign-out failed; local logout continued.'));
    expect(logout, contains(r'errorType=${error.runtimeType}'));
    expect(markerCommit, greaterThan(warning));
    expect(publication, greaterThan(markerCommit));
    expect(notify, greaterThan(publication));
  });

  test('AUD-T01C-SEC003-REMOTE-503 local logout commits and records unconfirmed remote result', () async {
    final store = await support.readyPhase5SqliteStore();
    addTearDown(support.shutdownPhase5SqliteStoreForTesting);
    await const VpsControlPlaneSettings(
      enabled: true,
      apiBaseUrl: 'https://logout.invalid',
    ).save();
    await AccountAuthCache.save(const AccountAuthCache(
      mode: 'login',
      accountId: 'audit-logout',
      storeId: 'ST-PHASE5',
      branchId: 'BR-PHASE5',
      subscriptionStatus: 'active',
      accountToken: 'audit-account-token',
      refreshToken: 'audit-refresh-token',
    ));
    final requests = <http.Request>[];
    final db = SqliteMigrationManager.database!;
    Future<int> warningCount() async => (await db.customSelect(
      "SELECT COUNT(*) AS n FROM app_logs WHERE action = 'remote_logout_failed_local_continued'",
    ).getSingle()).read<int>('n');
    final before = await warningCount();
    await http.runWithClient(() async {
      await store.security.logout();
    }, () => MockClient((request) async {
      requests.add(request);
      return http.Response('{"ok":false,"error":"controlled unavailable"}', 503);
    }));
    await AppLogger.flushPending();
    expect(requests, hasLength(1));
    expect(requests.single.url.path, '/api/auth/logout');
    expect(await warningCount(), before + 1);
    expect(store.security.activeUser, isNull);
    expect(store.security.rememberLogin, isFalse);
    expect(await _sqliteLocalValue('active_user_v1'), '');
    expect(await _sqliteLocalValue('remember_login_v1'), 'false');
    expect(AccountAuthCache.load(), isNull);
    expect(LocalDatabaseService.getSecureString('account_auth_account_token_v1'), isNull);
    expect(LocalDatabaseService.getSecureString('account_auth_refresh_token_v1'), isNull);
  });
}
