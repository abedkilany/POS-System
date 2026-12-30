import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/factory_reset_intent_service.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/product.dart';
import 'package:ventio/models/sensitive_action.dart';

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
      final recoveryService = File(
        'lib/data/app_store_persistence_sync_core_maintenance.dart',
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
      final resetBoundary = extractDartMethodSource(
        recoveryService,
        'Future<void> factoryResetLocalDevice(',
      );

      for (final route in [clearLocal, hostReset]) {
        expect(route, contains('requestSensitiveActionAuthorization('));
        expect(route, contains('SensitiveAction.databaseDestructive'));
        expect(
          route,
          contains('store.recovery.factoryResetLocalDevice(operationId: operationId)'),
        );
        expect(route, contains('FactoryResetIntentService.prepare()'));
        expect(route, contains('FactoryResetIntentService.complete(operationId)'));
        expect(route, isNot(contains('store.recovery.resetBusinessData(')));
      }
      expect(settingsReset, contains('verifyAdminPassword('));
      expect(settingsReset, contains('authorizeSensitiveAction('));
      expect(settingsReset, contains('SensitiveAction.databaseDestructive'));
      expect(
        settingsReset,
        contains('store.recovery.factoryResetLocalDevice(operationId: operationId)'),
      );
      expect(settingsReset, contains('FactoryResetIntentService.prepare()'));
      expect(
        settingsReset,
        contains('FactoryResetIntentService.complete(operationId)'),
      );
      expect(settingsReset, isNot(contains('store.recovery.resetBusinessData(')));
      expect(
        hostReset.indexOf('requestSensitiveActionAuthorization('),
        lessThan(
          hostReset.indexOf(
            'store.recovery.factoryResetLocalDevice(operationId: operationId)',
          ),
        ),
      );
      expect(hostReset, contains("hostSafety = 'no_connected_devices'"));
      expect(hostReset, contains("hostSafety = 'other_host_ready'"));
      expect(resetBoundary, contains('LocalDatabaseService.runSqliteAuthoritativeTransaction'));
      expect(resetBoundary, contains('_factoryResetReceiptKey'));
      expect(resetBoundary, contains('await persistCompletion?.call()'));
      expect(resetBoundary, contains('stableOperationId'));
      final receiptRead = resetBoundary.indexOf(
        'LocalDatabaseService.getString(_factoryResetReceiptKey)',
      );
      expect(
        resetBoundary.indexOf('requirePermission(AppPermission.settingsManage)'),
        lessThan(receiptRead),
      );
      expect(
        resetBoundary.indexOf(
          '_requireSensitiveActionAuthorization(SensitiveAction.databaseDestructive)',
        ),
        lessThan(receiptRead),
      );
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
      const operationId = 'r18-a05-sys008-failure-intent';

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
        await store.recovery.factoryResetLocalDevice(
          enforcePermission: false,
          operationId: operationId,
        );
      } catch (error) {
        failure = error;
      }

      expect(failure, isNotNull);
      expect(failure.toString(), contains(_lateResetFailure));
      expect(store.runtime.identity.toJson(), identityBefore);
      expect(await _storedValue(fixture, 'app_identity_v1'), durableIdentityBefore);
      expect(await _storedValue(fixture, 'sync_device_id_v1'), deviceIdBefore);
      expect(await _storedProduct(fixture), productBefore);
      expect(
        await fixture.database.customSelect(
          'SELECT value FROM local_key_values '
          "WHERE key = 'factory_reset_completed_operations_v1'",
        ).getSingleOrNull(),
        isNull,
      );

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
      expect(
        await fixture.database.customSelect(
          'SELECT value FROM local_key_values '
          "WHERE key = 'factory_reset_completed_operations_v1'",
        ).getSingleOrNull(),
        isNull,
      );

      await fixture.database.customStatement(
        'DROP TRIGGER r18_a05_abort_products_reset',
      );
      await fixture.store.recovery.factoryResetLocalDevice(
        enforcePermission: false,
        operationId: operationId,
      );
      final identityAfterRetry = fixture.store.runtime.identity.toJson();
      expect(fixture.store.runtime.identity.deviceId, isNot(deviceIdBefore));
      expect(
        await fixture.database.customSelect(
          'SELECT id FROM products WHERE id = ?',
          variables: <Variable<Object>>[Variable<String>(_resetProductId)],
        ).get(),
        isEmpty,
      );
      final receiptIds = jsonDecode(await _storedValue(
        fixture,
        'factory_reset_completed_operations_v1',
      )) as List<dynamic>;
      expect(receiptIds, equals(<String>[operationId]));
      final resetAuditCount = await fixture.database.customSelect(
        "SELECT COUNT(*) AS row_count FROM audit_logs "
        "WHERE action = 'factory_reset_started'",
      ).getSingle();
      expect(resetAuditCount.read<int>('row_count'), 1);

      await fixture.close();
      fixture = await M03Fixture.open(
        file: file,
        secureStorageValues: secureValues,
        preserveExistingIdentity: true,
      );
      expect(fixture.store.runtime.identity.toJson(), identityAfterRetry);
      final durableReceiptIds = jsonDecode(await _storedValue(
        fixture,
        'factory_reset_completed_operations_v1',
      )) as List<dynamic>;
      expect(durableReceiptIds, equals(<String>[operationId]));
      final durableResetAuditCount = await fixture.database.customSelect(
        "SELECT COUNT(*) AS row_count FROM audit_logs "
        "WHERE action = 'factory_reset_started'",
      ).getSingle();
      expect(durableResetAuditCount.read<int>('row_count'), 1);
    },
  );

  test(
    'SYS-007.retry_idempotency: same Host reset intent reuses the durable identity result after reopen',
    () async {
      final directory = await Directory.systemTemp.createTemp('r18-sys007-');
      final file = File('${directory.path}/factory-reset-replay.sqlite');
      final secureValues = <String, String>{};
      var fixture = await M03Fixture.open(
        file: file,
        secureStorageValues: secureValues,
      );
      addTearDown(() async {
        await fixture.close();
        if (await directory.exists()) await directory.delete(recursive: true);
      });
      await fixture.store.catalog.addOrUpdateProduct(
        Product(
          id: _resetProductId,
          code: 'R18-A05-RESET-REPLAY',
          name: 'Reset replay product',
          price: 19,
          cost: 7,
          stock: 3,
          category: 'R18 reset replay witness',
        ),
      );
      final operationId = await FactoryResetIntentService.prepare();
      await fixture.store.recovery.factoryResetLocalDevice(
        enforcePermission: false,
        operationId: operationId,
      );
      final firstResultIdentity = fixture.store.runtime.identity.toJson();
      final firstDeviceId = fixture.store.runtime.identity.deviceId;
      expect(firstDeviceId, isNotEmpty);
      final receiptIds = jsonDecode(await _storedValue(
        fixture,
        'factory_reset_completed_operations_v1',
      )) as List<dynamic>;
      expect(receiptIds, contains(operationId));
      final resetProductCount = await fixture.database.customSelect(
        'SELECT COUNT(*) AS row_count FROM products WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(_resetProductId)],
      ).getSingle();
      expect(resetProductCount.read<int>('row_count'), 0);
      final firstAuditCount = await fixture.database.customSelect(
        "SELECT COUNT(*) AS row_count FROM audit_logs "
        "WHERE action = 'factory_reset_started'",
      ).getSingle();
      expect(firstAuditCount.read<int>('row_count'), 1);

      await fixture.close();
      fixture = await M03Fixture.open(
        file: file,
        secureStorageValues: secureValues,
        preserveExistingIdentity: true,
      );
      expect(await FactoryResetIntentService.prepare(), operationId);
      expect(fixture.store.runtime.identity.toJson(), firstResultIdentity);
      final replayProductCount = await fixture.database.customSelect(
        'SELECT COUNT(*) AS row_count FROM products WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(_resetProductId)],
      ).getSingle();
      expect(replayProductCount.read<int>('row_count'), 0);
      await expectLater(
        fixture.store.recovery.factoryResetLocalDevice(
          operationId: operationId,
        ),
        throwsA(isA<SensitiveActionAuthRequiredException>()),
      );
      expect(fixture.store.runtime.identity.toJson(), firstResultIdentity);
      expect(
        await fixture.store.security.authorizeSensitiveAction(
          action: SensitiveAction.databaseDestructive,
          password: M03Fixture.ownerPassword,
        ),
        isTrue,
      );
      await fixture.store.recovery.factoryResetLocalDevice(
        operationId: operationId,
      );
      expect(fixture.store.runtime.identity.toJson(), firstResultIdentity);
      final replayAuditCount = await fixture.database.customSelect(
        "SELECT COUNT(*) AS row_count FROM audit_logs "
        "WHERE action = 'factory_reset_started'",
      ).getSingle();
      expect(replayAuditCount.read<int>('row_count'), 1);

      await FactoryResetIntentService.complete(operationId);
      final nextOperationId = await FactoryResetIntentService.prepare();
      expect(nextOperationId, isNot(operationId));
      await fixture.store.recovery.factoryResetLocalDevice(
        enforcePermission: false,
        operationId: nextOperationId,
      );
      expect(fixture.store.runtime.identity.deviceId, isNot(firstDeviceId));
      final distinctAuditCount = await fixture.database.customSelect(
        "SELECT COUNT(*) AS row_count FROM audit_logs "
        "WHERE action = 'factory_reset_started'",
      ).getSingle();
      expect(distinctAuditCount.read<int>('row_count'), 2);
      final identityAfterDistinctIntent =
          fixture.store.runtime.identity.toJson();
      await fixture.store.recovery.factoryResetLocalDevice(
        enforcePermission: false,
        operationId: operationId,
      );
      expect(
        fixture.store.runtime.identity.toJson(),
        identityAfterDistinctIntent,
      );
      final lateReplayAuditCount = await fixture.database.customSelect(
        "SELECT COUNT(*) AS row_count FROM audit_logs "
        "WHERE action = 'factory_reset_started'",
      ).getSingle();
      expect(lateReplayAuditCount.read<int>('row_count'), 2);
    },
  );

  test(
    'SYS-007.failure_atomicity: interrupted Host reset intent survives and retries once after reopen',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'r18-sys007-fail-',
      );
      final file = File('${directory.path}/factory-reset-intent-failure.sqlite');
      final secureValues = <String, String>{};
      var fixture = await M03Fixture.open(
        file: file,
        secureStorageValues: secureValues,
      );
      addTearDown(() async {
        await fixture.close();
        if (await directory.exists()) await directory.delete(recursive: true);
      });
      await fixture.store.catalog.addOrUpdateProduct(
        Product(
          id: _resetProductId,
          code: 'R18-A05-RESET-INTENT-FAIL',
          name: 'Reset intent retry product',
          price: 23,
          cost: 9,
          stock: 4,
          category: 'R18 reset intent retry witness',
        ),
      );
      final identityBefore = fixture.store.runtime.identity.toJson();
      final durableIdentityBefore = await _storedValue(fixture, 'app_identity_v1');
      final deviceIdBefore = await _storedValue(fixture, 'sync_device_id_v1');
      final productBefore = await _storedProduct(fixture);
      final operationId = await FactoryResetIntentService.prepare();

      await fixture.database.customStatement('''
        CREATE TRIGGER r18_a05_abort_intent_retry_reset
        BEFORE UPDATE ON products
        WHEN OLD.id = '$_resetProductId' AND NEW.deleted_at != OLD.deleted_at
        BEGIN
          SELECT RAISE(ABORT, 'R18 injected reset intent retry failure');
        END
      ''');
      Object? resetFailure;
      try {
        await fixture.store.recovery.factoryResetLocalDevice(
          enforcePermission: false,
          operationId: operationId,
        );
      } catch (error) {
        resetFailure = error;
      }
      expect(resetFailure, isNotNull);
      expect(
        resetFailure.toString(),
        contains('R18 injected reset intent retry failure'),
      );
      expect(fixture.store.runtime.identity.toJson(), identityBefore);
      expect(
        await _storedValue(fixture, 'app_identity_v1'),
        durableIdentityBefore,
      );
      expect(await _storedValue(fixture, 'sync_device_id_v1'), deviceIdBefore);
      expect(await _storedProduct(fixture), productBefore);
      expect(await FactoryResetIntentService.prepare(), operationId);
      expect(
        await fixture.database.customSelect(
          'SELECT value FROM local_key_values '
          "WHERE key = 'factory_reset_completed_operations_v1'",
        ).getSingleOrNull(),
        isNull,
      );

      await fixture.close();
      fixture = await M03Fixture.open(
        file: file,
        secureStorageValues: secureValues,
        preserveExistingIdentity: true,
      );
      expect(await FactoryResetIntentService.prepare(), operationId);
      expect(fixture.store.runtime.identity.toJson(), identityBefore);
      expect(
        await _storedValue(fixture, 'app_identity_v1'),
        durableIdentityBefore,
      );
      expect(await _storedProduct(fixture), productBefore);
      await fixture.database.customStatement(
        'DROP TRIGGER r18_a05_abort_intent_retry_reset',
      );

      await fixture.store.recovery.factoryResetLocalDevice(
        enforcePermission: false,
        operationId: operationId,
      );
      final identityAfterRetry = fixture.store.runtime.identity.toJson();
      expect(fixture.store.runtime.identity.deviceId, isNot(deviceIdBefore));
      expect(
        await fixture.database.customSelect(
          'SELECT id FROM products WHERE id = ?',
          variables: <Variable<Object>>[Variable<String>(_resetProductId)],
        ).get(),
        isEmpty,
      );
      final receiptIds = jsonDecode(await _storedValue(
        fixture,
        'factory_reset_completed_operations_v1',
      )) as List<dynamic>;
      expect(receiptIds, equals(<String>[operationId]));
      final resetAuditCount = await fixture.database.customSelect(
        "SELECT COUNT(*) AS row_count FROM audit_logs "
        "WHERE action = 'factory_reset_started'",
      ).getSingle();
      expect(resetAuditCount.read<int>('row_count'), 1);

      await fixture.close();
      fixture = await M03Fixture.open(
        file: file,
        secureStorageValues: secureValues,
        preserveExistingIdentity: true,
      );
      expect(fixture.store.runtime.identity.toJson(), identityAfterRetry);
      expect(await FactoryResetIntentService.prepare(), operationId);
      final durableReceiptIds = jsonDecode(await _storedValue(
        fixture,
        'factory_reset_completed_operations_v1',
      )) as List<dynamic>;
      expect(durableReceiptIds, equals(<String>[operationId]));
      final durableResetAuditCount = await fixture.database.customSelect(
        "SELECT COUNT(*) AS row_count FROM audit_logs "
        "WHERE action = 'factory_reset_started'",
      ).getSingle();
      expect(durableResetAuditCount.read<int>('row_count'), 1);
    },
  );
}
