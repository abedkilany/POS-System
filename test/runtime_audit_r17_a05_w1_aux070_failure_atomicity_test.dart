import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/direct_sync_settings.dart';
import 'package:ventio/core/services/sync_diagnostics_log.dart';
import 'package:ventio/core/sync_unified/sync_unified.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/features/settings/settings_page.dart';
import 'package:ventio/models/app_identity.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/customer.dart';
import 'package:ventio/models/product.dart';
import 'package:ventio/models/user_role.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

Product _restoreProduct(String name) => Product(
      id: 'r17-a05-aux070-failure-product',
      code: 'R17-A05-AUX070-FAIL',
      name: name,
      price: 23,
      cost: 12,
      stock: 0,
      category: 'R17 restore failure witness',
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'AUX-070.failure_atomicity: active Direct sync failure preserves the completed selected restore in memory and SQLite',
    () async {
      final fixture = await M03Fixture.open();
      const customerId = 'r17-a05-aux070-failure-unselected-customer';
      await fixture.store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'r17-a05-w1-aux070-failure-actor',
          fullName: 'R17 AUX-070 failure actor',
          username: 'r17-a05-w1-aux070-failure-actor',
          passwordHash: '',
          roleId: 'r17-a05-w1-aux070-failure-role',
        ),
        currentRole: 'r17-a05-w1-aux070-failure-role',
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
      const directSettings = DirectSyncSettings(
        apiBaseUrl: 'https://direct.example.invalid',
        peerDeviceId: 'r17-a05-aux070-failure-peer',
        setupComplete: true,
      );
      await directSettings.save();

      await fixture.store.catalog.addOrUpdateProduct(
        _restoreProduct('Archived product value'),
      );
      final backup = await fixture.store.recovery.exportBackupJson();
      await fixture.store.catalog.addOrUpdateProduct(
        _restoreProduct('Live product value'),
      );
      await fixture.store.commerce.addOrUpdateCustomer(
        Customer(
          id: customerId,
          name: 'Unselected customer value',
          phone: '555-0171',
          address: 'Failure witness address',
        ),
      );
      final directSettingsRowBefore = await fixture.database.customSelect(
        "SELECT value FROM settings WHERE key = 'direct_sync_settings_v1'",
      ).getSingle();
      final directSettingsBefore = directSettingsRowBefore.read<String>('value');

      await fixture.store.recovery.importBackupJson(
        backup,
        selectedSectionIds: const <String>{'products'},
      );
      final sequenceAfterRestore = fixture.store.sync.sequence;
      final restoreEventsBefore = await fixture.database.customSelect(
        "SELECT COUNT(*) AS row_count FROM sync_events "
        "WHERE entity_type = 'system' AND operation = 'restore_snapshot_ready'",
      ).getSingle();
      expect(restoreEventsBefore.read<int>('row_count'), 1);
      expect(
        fixture.store.catalog.productById('r17-a05-aux070-failure-product')?.name,
        'Archived product value',
      );
      expect(
        fixture.store.commerce.customers
            .singleWhere((customer) => customer.id == customerId)
            .name,
        'Unselected customer value',
      );

      SyncDiagnosticsLog.clearSyncTrace();
      var activeSyncCalls = 0;
      Future<UnifiedSyncResult> failActiveSync() async {
        activeSyncCalls++;
        throw StateError('r17 controlled active Direct sync failure');
      }
      await SettingsBackupActions.publishImportedSnapshotToActiveTransport(
        fixture.store,
        runActiveSync: failActiveSync,
      );

      expect(activeSyncCalls, 1);
      expect(
        SyncDiagnosticsLog.syncTraceLines.any((line) =>
            line.contains('backupImport:activeDirectHostFailed') &&
            line.contains('r17 controlled active Direct sync failure')),
        isTrue,
      );
      expect(
        fixture.store.catalog.productById('r17-a05-aux070-failure-product')?.name,
        'Archived product value',
      );
      expect(
        fixture.store.commerce.customers
            .singleWhere((customer) => customer.id == customerId)
            .name,
        'Unselected customer value',
      );
      expect(fixture.store.sync.sequence, sequenceAfterRestore);
      final durableProducts = await BusinessSqliteStore.readProducts(
        fixture.database,
      );
      expect(
        durableProducts
            .singleWhere((product) =>
                product.id == 'r17-a05-aux070-failure-product')
            .name,
        'Archived product value',
      );
      final durableCustomers = await BusinessSqliteStore.readCustomers(
        fixture.database,
      );
      expect(
        durableCustomers.singleWhere((customer) => customer.id == customerId).name,
        'Unselected customer value',
      );
      final restoreEventsAfter = await fixture.database.customSelect(
        "SELECT COUNT(*) AS row_count FROM sync_events "
        "WHERE entity_type = 'system' AND operation = 'restore_snapshot_ready'",
      ).getSingle();
      expect(restoreEventsAfter.read<int>('row_count'), 1);
      final directSettingsRowAfter = await fixture.database.customSelect(
        "SELECT value FROM settings WHERE key = 'direct_sync_settings_v1'",
      ).getSingle();
      expect(directSettingsRowAfter.read<String>('value'), directSettingsBefore);
    },
  );
}
