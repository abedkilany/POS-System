import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/direct_sync_settings.dart';
import 'package:ventio/core/sync_unified/sync_unified.dart';
import 'package:ventio/features/settings/settings_page.dart';
import 'package:ventio/models/app_identity.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/customer.dart';
import 'package:ventio/models/product.dart';
import 'package:ventio/models/user_role.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

Product _replayRestoreProduct(String name) => Product(
      id: 'r17-a05-aux070-replay-product',
      code: 'R17-A05-AUX070-REPLAY',
      name: name,
      price: 41,
      cost: 23,
      stock: 0,
      category: 'R17 replay witness',
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'AUX-070.retry_idempotency: replaying the same selected restore creates a second generation and event',
    () async {
      final fixture = await M03Fixture.open();
      const productId = 'r17-a05-aux070-replay-product';
      const customerId = 'r17-a05-aux070-replay-customer';
      await fixture.store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'r17-a05-w1-aux070-replay-actor',
          fullName: 'R17 AUX-070 replay actor',
          username: 'r17-a05-w1-aux070-replay-actor',
          passwordHash: '',
          roleId: 'r17-a05-w1-aux070-replay-role',
        ),
        currentRole: 'r17-a05-w1-aux070-replay-role',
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
        peerDeviceId: 'r17-a05-aux070-replay-peer',
        setupComplete: true,
      ).save();

      await fixture.store.catalog.addOrUpdateProduct(
        _replayRestoreProduct('Backup replay value'),
      );
      final sameBackupJson = await fixture.store.recovery.exportBackupJson();
      const sameSelection = <String>{'products'};
      await fixture.store.catalog.addOrUpdateProduct(
        _replayRestoreProduct('Current value before replay'),
      );
      await fixture.store.commerce.addOrUpdateCustomer(
        Customer(
          id: customerId,
          name: 'Unselected replay customer',
          phone: '555-0175',
          address: 'Replay witness address',
        ),
      );
      final directCalls = <int>[];
      var activeHostCalls = 0;
      Future<UnifiedSyncResult> controlledActiveHostSync() async {
        activeHostCalls++;
        return const UnifiedSyncResult(
          ok: true,
          message: 'Controlled active Host syncNow returned.',
        );
      }

      for (var attempt = 1; attempt <= 2; attempt++) {
        await fixture.store.recovery.importBackupJson(
          sameBackupJson,
          selectedSectionIds: sameSelection,
        );
        directCalls.add(fixture.store.sync.sequence);
        await SettingsBackupActions.publishImportedSnapshotToActiveTransport(
          fixture.store,
          runActiveSync: controlledActiveHostSync,
        );
      }

      expect(activeHostCalls, 2);
      expect(directCalls[1], greaterThan(directCalls[0]));
      expect(fixture.store.catalog.productById(productId)?.name,
          'Backup replay value');
      expect(
        fixture.store.commerce.customers
            .singleWhere((customer) => customer.id == customerId)
            .name,
        'Unselected replay customer',
      );
      final productRows = await fixture.database.customSelect(
        'SELECT id, name, code FROM products WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(productId)],
      ).get();
      expect(productRows, hasLength(1));
      expect(productRows.single.read<String>('name'), 'Backup replay value');
      final restoreEvents = await fixture.database.customSelect(
        "SELECT id, payload_json, sequence FROM sync_events "
        "WHERE entity_type = 'system' AND operation = 'restore_snapshot_ready' "
        'ORDER BY sequence ASC',
      ).get();
      expect(restoreEvents, hasLength(2));
      final generations = restoreEvents.map((row) {
        final payload = jsonDecode(row.read<String>('payload_json'))
            as Map<String, dynamic>;
        return payload['snapshotGeneration'] as String;
      }).toList();
      final commandIds = restoreEvents.map((row) {
        final payload = jsonDecode(row.read<String>('payload_json'))
            as Map<String, dynamic>;
        return payload['commandId'] as String;
      }).toList();
      expect(generations.toSet(), hasLength(2));
      expect(commandIds.toSet(), hasLength(2));
      final currentGeneration = await fixture.database.customSelect(
        "SELECT value FROM settings WHERE key = 'host_snapshot_generation_v1'",
      ).getSingle();
      expect(currentGeneration.read<String>('value'), generations.last);
      final restoreAuditRows = await fixture.database.customSelect(
        "SELECT id FROM audit_logs WHERE action = 'restore_success' "
        "AND entity_type = 'backup'",
      ).get();
      expect(restoreAuditRows, hasLength(2));
    },
  );
}
