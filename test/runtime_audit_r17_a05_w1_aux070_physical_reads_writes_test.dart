import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/direct_sync_settings.dart';
import 'package:ventio/core/services/sync_diagnostics_log.dart';
import 'package:ventio/core/sync_unified/sync_unified.dart';
import 'package:ventio/features/settings/settings_page.dart';
import 'package:ventio/models/app_identity.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/customer.dart';
import 'package:ventio/models/product.dart';
import 'package:ventio/models/user_role.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

Product _physicalRestoreProduct(String name) => Product(
      id: 'r17-a05-aux070-physical-product',
      code: 'R17-A05-AUX070-PHYSICAL',
      name: name,
      price: 31,
      cost: 17,
      stock: 0,
      category: 'R17 physical restore witness',
    );

Future<Map<String, dynamic>?> _settingsRow(M03Fixture fixture, String key) async {
  final rows = await fixture.database.customSelect(
    'SELECT key, value, updated_at FROM settings WHERE key = ?',
    variables: <Variable<Object>>[Variable<String>(key)],
  ).get();
  return rows.isEmpty ? null : rows.single.data;
}

Future<Map<String, dynamic>> _physicalState(
  M03Fixture fixture,
  String customerId,
  String productId,
) async {
  final product = await fixture.database.customSelect(
    'SELECT id, entity_type, name, code, price, cost, category, created_at, '
    'updated_at, deleted_at, device_id, sync_status, store_id, branch_id, '
    'version, last_modified_by_device_id FROM products WHERE id = ?',
    variables: <Variable<Object>>[Variable<String>(productId)],
  ).getSingle();
  final customer = await fixture.database.customSelect(
    'SELECT id, entity_type, name, phone, address, created_at, updated_at, '
    'deleted_at, device_id, sync_status, store_id, branch_id, version, '
    'last_modified_by_device_id FROM customers WHERE id = ?',
    variables: <Variable<Object>>[Variable<String>(customerId)],
  ).getSingle();
  final restoreEvents = await fixture.database.customSelect(
    "SELECT id, entity_type, entity_id, operation, device_id, store_id, "
    "branch_id, payload_json, is_synced, created_at, synced_at, store_epoch, "
    "sequence FROM sync_events WHERE entity_type = 'system' "
    "AND operation = 'restore_snapshot_ready' ORDER BY sequence DESC LIMIT 1",
  ).get();
  final restoreEvent = restoreEvents.isEmpty ? null : restoreEvents.single;
  final pending = restoreEvent == null
      ? <QueryRow>[]
      : await fixture.database.customSelect(
          'SELECT id, event_id, entity_type, entity_id, operation, device_id, '
          'store_id, branch_id, payload_json, created_at, store_epoch, sequence '
          'FROM pending_sync_changes WHERE event_id = ?',
          variables: <Variable<Object>>[
            Variable<String>(restoreEvent.read<String>('id')),
          ],
        ).get();
  final queue = restoreEvent == null
      ? <QueryRow>[]
      : await fixture.database.customSelect(
          'SELECT id, change_id, target, status, attempts, last_error, next_retry_at, '
          'created_at, updated_at FROM sync_queue WHERE change_id = ?',
          variables: <Variable<Object>>[
            Variable<String>(restoreEvent.read<String>('id')),
          ],
        ).get();
  return <String, dynamic>{
    'product': product.data,
    'customer': customer.data,
    'restoreEvent': restoreEvent?.data,
    'pendingRestoreChange': pending.map((row) => row.data).toList(),
    'restoreQueueRows': queue.map((row) => row.data).toList(),
    'settings': <String, dynamic>{
      'direct_sync_settings_v1': await _settingsRow(
        fixture,
        'direct_sync_settings_v1',
      ),
      'host_snapshot_generation_v1': await _settingsRow(
        fixture,
        'host_snapshot_generation_v1',
      ),
      'host_restore_command_id_v1': await _settingsRow(
        fixture,
        'host_restore_command_id_v1',
      ),
      'sync_sequence_v1': await _settingsRow(fixture, 'sync_sequence_v1'),
    },
  };
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'AUX-070.physical_reads_writes: selected restore and active Host dispatch preserve exact SQLite row boundaries',
    () async {
      final fixture = await M03Fixture.open();
      const productId = 'r17-a05-aux070-physical-product';
      const customerId = 'r17-a05-aux070-physical-customer';
      await fixture.store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'r17-a05-w1-aux070-physical-actor',
          fullName: 'R17 AUX-070 physical actor',
          username: 'r17-a05-w1-aux070-physical-actor',
          passwordHash: '',
          roleId: 'r17-a05-w1-aux070-physical-role',
        ),
        currentRole: 'r17-a05-w1-aux070-physical-role',
        permissions: {
          AppPermission.backupExport,
          AppPermission.backupRestore,
          AppPermission.productsManage,
          AppPermission.customersManage,
        },
        rememberLogin: false,
      );
      await fixture.store.runtime.updateIdentityDuringSetup(
        fixture.store.runtime.identity.copyWith(
          syncMode: SyncMode.directConnected,
          activeSyncTransport: 'direct',
        ),
      );
      await const DirectSyncSettings(
        apiBaseUrl: 'https://direct.example.invalid',
        peerDeviceId: 'r17-a05-aux070-physical-peer',
        setupComplete: true,
      ).save();

      await fixture.store.catalog.addOrUpdateProduct(
        _physicalRestoreProduct('Archived physical product'),
      );
      final backup = await fixture.store.recovery.exportBackupJson();
      await fixture.store.catalog.addOrUpdateProduct(
        _physicalRestoreProduct('Live physical product'),
      );
      await fixture.store.commerce.addOrUpdateCustomer(
        Customer(
          id: customerId,
          name: 'Unselected physical customer',
          phone: '555-0173',
          address: 'Physical witness address',
        ),
      );
      final beforeRestore = await _physicalState(
        fixture,
        customerId,
        productId,
      );
      expect((beforeRestore['product'] as Map<String, dynamic>)['name'],
          'Live physical product');
      expect(beforeRestore['restoreEvent'], isNull);

      await fixture.store.recovery.importBackupJson(
        backup,
        selectedSectionIds: const <String>{'products'},
      );
      final afterRestore = await _physicalState(fixture, customerId, productId);
      expect((afterRestore['product'] as Map<String, dynamic>)['name'],
          'Archived physical product');
      expect(afterRestore['customer'], beforeRestore['customer']);
      expect(
        ((afterRestore['settings'] as Map<String, dynamic>)[
            'direct_sync_settings_v1']),
        ((beforeRestore['settings'] as Map<String, dynamic>)[
            'direct_sync_settings_v1']),
      );
      expect(
        (afterRestore['settings'] as Map<String, dynamic>)['host_snapshot_generation_v1'],
        isNotNull,
      );
      final restorePayload = jsonDecode(
        (afterRestore['restoreEvent'] as Map<String, dynamic>)['payload_json']
            as String,
      ) as Map<String, dynamic>;
      expect(restorePayload['reason'], 'manual_full_device_backup_import');
      expect(restorePayload['snapshotGeneration'], isNotEmpty);
      expect(
        (afterRestore['restoreEvent'] as Map<String, dynamic>)['entity_id'],
        'store',
      );
      expect(
        (afterRestore['pendingRestoreChange'] as List<dynamic>),
        hasLength(1),
      );
      expect(
        restorePayload['snapshotGeneration'],
        ((afterRestore['settings'] as Map<String, dynamic>)[
            'host_snapshot_generation_v1'] as Map<String, dynamic>)['value'],
      );
      final syncSequenceSetting = ((afterRestore['settings']
          as Map<String, dynamic>)['sync_sequence_v1'] as Map<String, dynamic>);
      expect(
        int.parse(syncSequenceSetting['value'] as String),
        (afterRestore['restoreEvent'] as Map<String, dynamic>)['sequence'],
      );

      SyncDiagnosticsLog.clearSyncTrace();
      var activeHostCalls = 0;
      Future<UnifiedSyncResult> controlledActiveHostDispatch() async {
        activeHostCalls++;
        return const UnifiedSyncResult(
          ok: true,
          message: 'Controlled active Host syncNow returned.',
        );
      }
      await SettingsBackupActions.publishImportedSnapshotToActiveTransport(
        fixture.store,
        runActiveSync: controlledActiveHostDispatch,
      );
      final afterDispatch = await _physicalState(fixture, customerId, productId);

      expect(activeHostCalls, 1);
      expect(afterDispatch, equals(afterRestore));
      expect(
        SyncDiagnosticsLog.syncTraceLines
            .where((line) => line.contains('backupImport:activeDirectHostSyncInvoked')),
        hasLength(1),
      );
      expect(
        SyncDiagnosticsLog.syncTraceLines
            .where((line) => line.contains('backupImport:activeDirectHostSyncReturned')),
        hasLength(1),
      );
    },
  );
}
