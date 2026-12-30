import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/product.dart';

import 'helpers/dart_library_source.dart';
import 'runtime_audit_t01c_m03_fixture.dart';

const _resetProductId = 'r18-a05-reset-atomicity-product';
const _lateResetFailure = 'R18 injected late product reset failure';

Future<String> _storedValue(M03Fixture fixture, String key) async {
  final row = await fixture.database.customSelect(
    'SELECT value FROM local_key_values WHERE key = ?',
    variables: <Variable<Object>>[Variable<String>(key)],
  ).getSingle();
  return row.read<String>('value');
}

Future<Map<String, Object?>> _storedProduct(M03Fixture fixture) async {
  final row = await fixture.database.customSelect(
    'SELECT * FROM products WHERE id = ?',
    variables: const <Variable<Object>>[
      Variable<String>(_resetProductId),
    ],
  ).getSingle();
  return row.data;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'SYS-008 clear and Host reset routes share the guarded factory-reset boundary',
    () {
      final backupActions = File(
        'lib/features/settings/settings_page_backup.dart',
      ).readAsStringSync();
      final settingsActions = File(
        'lib/features/settings/settings_page_data_actions.dart',
      ).readAsStringSync();
      final clearLocal = extractDartMethodSource(
        backupActions,
        'static Future<void> clearLocalData(',
      );
      final hostReset = extractDartMethodSource(
        backupActions,
        'static Future<void> resetBusinessData(',
      );
      final settingsReset = extractDartMethodSource(
        settingsActions,
        'Future<void> _resetBusinessData(BuildContext context)',
      );

      for (final route in [clearLocal, hostReset]) {
        expect(route, contains('requestSensitiveActionAuthorization('));
        expect(route, contains('SensitiveAction.databaseDestructive'));
        expect(route, contains('store.recovery.factoryResetLocalDevice()'));
        expect(route, isNot(contains('store.recovery.resetBusinessData(')));
      }
      expect(settingsReset, contains('verifyAdminPassword('));
      expect(settingsReset, contains('authorizeSensitiveAction('));
      expect(settingsReset, contains('SensitiveAction.databaseDestructive'));
      expect(settingsReset, contains('store.recovery.factoryResetLocalDevice()'));
      expect(settingsReset, isNot(contains('store.recovery.resetBusinessData(')));
      expect(
        hostReset.indexOf('requestSensitiveActionAuthorization('),
        lessThan(hostReset.indexOf('store.recovery.factoryResetLocalDevice()')),
      );
      expect(hostReset, contains("hostSafety = 'no_connected_devices'"));
      expect(hostReset, contains("hostSafety = 'other_host_ready'"));
    },
  );

  test(
    'SYS-008.failure_atomicity: late local factory reset failure retains identity and business preimages',
    () async {
      final directory = await Directory.systemTemp.createTemp('r18-sys008-');
      final file = File('${directory.path}/factory-reset.sqlite');
      final secureValues = <String, String>{};
      var fixture = await M03Fixture.open(
        file: file,
        secureStorageValues: secureValues,
      );
      addTearDown(() async {
        await fixture.close();
        if (await directory.exists()) await directory.delete(recursive: true);
      });
      final store = fixture.store;
      await store.catalog.addOrUpdateProduct(
        Product(
          id: _resetProductId,
          code: 'R18-A05-RESET-ATOMICITY',
          name: 'Pre-reset product',
          price: 19,
          cost: 7,
          stock: 3,
          category: 'R18 reset witness',
        ),
      );
      final identityBefore = store.runtime.identity.toJson();
      final durableIdentityBefore = await _storedValue(fixture, 'app_identity_v1');
      final deviceIdBefore = await _storedValue(fixture, 'sync_device_id_v1');
      final productBefore = await _storedProduct(fixture);

      await fixture.database.customStatement('''
        CREATE TRIGGER r18_a05_abort_products_reset
        BEFORE UPDATE ON products
        WHEN OLD.id = '$_resetProductId' AND NEW.deleted_at != OLD.deleted_at
        BEGIN
          SELECT RAISE(ABORT, '$_lateResetFailure');
        END
      ''');

      Object? failure;
      try {
        await store.recovery.factoryResetLocalDevice(enforcePermission: false);
      } catch (error) {
        failure = error;
      }

      expect(failure, isNotNull);
      expect(failure.toString(), contains(_lateResetFailure));
      expect(store.runtime.identity.toJson(), identityBefore);
      expect(await _storedValue(fixture, 'app_identity_v1'), durableIdentityBefore);
      expect(await _storedValue(fixture, 'sync_device_id_v1'), deviceIdBefore);
      expect(await _storedProduct(fixture), productBefore);

      await fixture.close();
      fixture = await M03Fixture.open(
        file: file,
        secureStorageValues: secureValues,
        preserveExistingIdentity: true,
      );
      expect(fixture.store.runtime.identity.toJson(), identityBefore);
      expect(
        await _storedValue(fixture, 'app_identity_v1'),
        durableIdentityBefore,
      );
      expect(await _storedValue(fixture, 'sync_device_id_v1'), deviceIdBefore);
      expect(await _storedProduct(fixture), productBefore);

      await fixture.database.customStatement(
        'DROP TRIGGER r18_a05_abort_products_reset',
      );
      // This is local factory-reset failure evidence only. It does not establish
      // SYS-007 reset-intent replay, SQL write-mode receipts, or external reset
      // recovery. Execution remains NOT_RUN.
    },
  );

  test(
    'SYS-007.retry_idempotency: reset intent receipt is still required by the recovery API',
    () async {
      final fixture = await M03Fixture.open();
      addTearDown(fixture.close);
      final source = await _storedValue(fixture, 'app_identity_v1');
      final decoded = jsonDecode(source) as Map<String, dynamic>;
      expect(decoded['deviceId'], fixture.store.runtime.identity.deviceId);
      // The indexed recovery API currently accepts only resetBusinessData() or
      // factoryResetLocalDevice(); no request ID or durable receipt is exposed.
      // This bounded witness records the missing contract and makes no claim
      // that replay after response loss is idempotent. Execution remains NOT_RUN.
      expect(fixture.store.runtime.identity.deviceId, isNotEmpty);
    },
    skip: 'NOT_RUN: durable reset-intent API is not exposed by the recovery port.',
  );
}
