import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/account_auth_service.dart';
import 'package:ventio/core/services/local_database_service.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

const _secureStorageChannel =
    MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
const _adminKey = 'account_auth_admin_token_v1';
const _accountKey = 'account_auth_account_token_v1';
const _refreshKey = 'account_auth_refresh_token_v1';
const _migrationMarkerKey = 'account_auth_secret_migration_pending_v1';

void _installSecureStorage(Map<String, String> physicalValues, {
  bool Function(String key, String value)? shouldFailWrite,
  Future<void> Function(String key, String value)? beforeWrite,
}) {
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(_secureStorageChannel, (call) async {
    final args = call.arguments as Map? ?? const <Object?, Object?>{};
    final key = (args['key'] ?? '').toString();
    switch (call.method) {
      case 'read':
        return physicalValues[key];
      case 'write':
        final value = (args['value'] ?? '').toString();
        if (beforeWrite != null) await beforeWrite(key, value);
        if (shouldFailWrite?.call(key, value) == true) {
          throw PlatformException(code: 'injected_secure_store_write_failure');
        }
        physicalValues[key] = value;
        return null;
      case 'delete':
        physicalValues.remove(key);
        return null;
      case 'deleteAll':
        physicalValues.clear();
        return null;
      case 'containsKey':
        return physicalValues.containsKey(key);
      case 'readAll':
        return Map<String, String>.of(physicalValues);
    }
    throw MissingPluginException(call.method);
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('AUX-080.failure_atomicity and reversal resume partial secure writes through a nonsecret marker', () async {
    final directory = await Directory.systemTemp.createTemp('t01c_aux080_');
    final file = File('${directory.path}/legacy-credentials.sqlite');
    final physicalValues = <String, String>{};
    var fixture = await M03Fixture.open(
      file: file,
      secureStorageValues: physicalValues,
    );
    var failAccountWrite = true;
    _installSecureStorage(
      physicalValues,
      shouldFailWrite: (key, _) => key == _accountKey && failAccountWrite,
    );
    addTearDown(() async {
      await fixture.close();
      if (await directory.exists()) await directory.delete(recursive: true);
    });

    const legacyAdmin = 'legacy-admin-credential-01';
    const legacyAccount = 'legacy-account-credential-02';
    const legacyRefresh = 'legacy-refresh-credential-03';
    final legacyJson = <String, Object?>{
      'mode': 'account',
      'accountId': 'legacy-account-scope',
      'storeId': 'ST-LEGACY-AUDIT',
      'branchId': 'BR-LEGACY-AUDIT',
      'subscriptionStatus': 'active',
      'accountType': 'store_owner',
      'adminToken': legacyAdmin,
      'accountToken': legacyAccount,
      'refreshToken': legacyRefresh,
    };
    final rawLegacy = jsonEncode(legacyJson);
    await LocalDatabaseService.setString(AccountAuthCache.key, rawLegacy);

    await AccountAuthCache.migrateLegacySecrets();
    expect(LocalDatabaseService.getString(AccountAuthCache.key), rawLegacy);
    expect(physicalValues[_adminKey], legacyAdmin);
    expect(physicalValues.containsKey(_accountKey), isFalse);
    final partialMarker = LocalDatabaseService.getString(_migrationMarkerKey)!;
    final partialMarkerJson = jsonDecode(partialMarker) as Map<String, dynamic>;
    expect(partialMarkerJson['phase'], 'copying');
    expect(partialMarkerJson['accountId'], 'legacy-account-scope');
    expect(partialMarkerJson['storeId'], 'ST-LEGACY-AUDIT');
    expect(partialMarkerJson['branchId'], 'BR-LEGACY-AUDIT');
    for (final token in <String>[legacyAdmin, legacyAccount, legacyRefresh]) {
      expect(partialMarker, isNot(contains(token)));
    }

    failAccountWrite = false;
    await fixture.database.customStatement('''
      CREATE TEMP TRIGGER aux080_reject_cache_sanitization
      BEFORE INSERT ON local_key_values
      WHEN NEW.key = 'account_auth_cache_v1'
      BEGIN SELECT RAISE(ABORT, 'AUX-080 injected SQLite cache publication failure'); END
    ''');
    await AccountAuthCache.migrateLegacySecrets();
    expect(LocalDatabaseService.getString(AccountAuthCache.key), rawLegacy);
    final verifiedMarker = jsonDecode(
      LocalDatabaseService.getString(_migrationMarkerKey)!,
    ) as Map<String, dynamic>;
    expect(verifiedMarker['phase'], 'verified');
    expect(physicalValues[_adminKey], legacyAdmin);
    expect(physicalValues[_accountKey], legacyAccount);
    expect(physicalValues[_refreshKey], legacyRefresh);
    await fixture.database.customStatement(
      'DROP TRIGGER IF EXISTS aux080_reject_cache_sanitization',
    );

    await fixture.close();
    fixture = await M03Fixture.open(
      file: file,
      secureStorageValues: physicalValues,
      preserveExistingIdentity: true,
    );
    final markerAfterReopen = LocalDatabaseService.getString(_migrationMarkerKey);
    expect(markerAfterReopen, isNotNull);
    await AccountAuthCache.migrateLegacySecrets();

    final safeJson = jsonDecode(LocalDatabaseService.getString(AccountAuthCache.key)!)
        as Map<String, dynamic>;
    expect(safeJson['accountId'], 'legacy-account-scope');
    expect(safeJson.containsKey('adminToken'), isFalse);
    expect(safeJson.containsKey('accountToken'), isFalse);
    expect(safeJson.containsKey('refreshToken'), isFalse);
    expect(LocalDatabaseService.getString(_migrationMarkerKey), isNull);
    expect(await LocalDatabaseService.readSecureStringStrict(_adminKey), legacyAdmin);
    expect(await LocalDatabaseService.readSecureStringStrict(_accountKey), legacyAccount);
    expect(await LocalDatabaseService.readSecureStringStrict(_refreshKey), legacyRefresh);
    expect(AccountAuthCache.load()?.accountToken, legacyAccount);
  });

  test('AUX-080.reversal waits for migration before publishing a newer account scope', () async {
    final physicalValues = <String, String>{};
    final fixture = await M03Fixture.open(secureStorageValues: physicalValues);
    addTearDown(fixture.close);
    final accountWriteEntered = Completer<void>();
    final releaseAccountWrite = Completer<void>();
    var newScopeWriteStarted = false;
    _installSecureStorage(
      physicalValues,
      beforeWrite: (key, value) async {
        if (key == _accountKey && value == 'legacy-account-token') {
          if (!accountWriteEntered.isCompleted) accountWriteEntered.complete();
          await releaseAccountWrite.future;
        }
        if (value == 'new-scope-admin-token') newScopeWriteStarted = true;
      },
    );
    await LocalDatabaseService.setString(AccountAuthCache.key, jsonEncode(<String, Object?>{
      'mode': 'account',
      'accountId': 'legacy-scope',
      'storeId': 'ST-LEGACY',
      'branchId': 'BR-LEGACY',
      'adminToken': 'legacy-admin-token',
      'accountToken': 'legacy-account-token',
      'refreshToken': 'legacy-refresh-token',
    }));

    final migration = AccountAuthCache.migrateLegacySecrets();
    await accountWriteEntered.future;
    final newerSave = AccountAuthCache.saveStrict(const AccountAuthCache(
      mode: 'account',
      accountId: 'new-account-scope',
      storeId: 'ST-NEWER',
      branchId: 'BR-NEWER',
      subscriptionStatus: 'active',
      adminToken: 'new-scope-admin-token',
      accountToken: 'new-scope-account-token',
      refreshToken: 'new-scope-refresh-token',
    ));
    await Future<void>.delayed(Duration.zero);
    expect(newScopeWriteStarted, isFalse);
    releaseAccountWrite.complete();
    await migration;
    await newerSave;

    final currentCache = AccountAuthCache.load();
    expect(currentCache?.accountId, 'new-account-scope');
    expect(currentCache?.storeId, 'ST-NEWER');
    expect(await LocalDatabaseService.readSecureStringStrict(_adminKey),
        'new-scope-admin-token');
    expect(await LocalDatabaseService.readSecureStringStrict(_accountKey),
        'new-scope-account-token');
    expect(await LocalDatabaseService.readSecureStringStrict(_refreshKey),
        'new-scope-refresh-token');
    expect(LocalDatabaseService.getString(_migrationMarkerKey), isNull);
  });
}
