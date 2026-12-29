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

Product _normalRestoreProduct(String name) => Product(
      id: 'r17-a05-aux070-normal-product',
      code: 'R17-A05-AUX070-NORMAL',
      name: name,
      price: 27,
      cost: 15,
      stock: 0,
      category: 'R17 normal restore witness',
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'AUX-070.normal: selected product restore persists before one active Direct Host sync invocation',
    () async {
      final fixture = await M03Fixture.open();
      const customerId = 'r17-a05-aux070-normal-unselected-customer';
      await fixture.store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'r17-a05-w1-aux070-normal-actor',
          fullName: 'R17 AUX-070 normal actor',
          username: 'r17-a05-w1-aux070-normal-actor',
          passwordHash: '',
          roleId: 'r17-a05-w1-aux070-normal-role',
        ),
        currentRole: 'r17-a05-w1-aux070-normal-role',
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
        peerDeviceId: 'r17-a05-aux070-normal-peer',
        setupComplete: true,
      );
      await directSettings.save();
      final storeId = fixture.store.runtime.identity.storeId;

      await fixture.store.catalog.addOrUpdateProduct(
        _normalRestoreProduct('Archived expected product'),
      );
      final backup = await fixture.store.recovery.exportBackupJson();
      await fixture.store.catalog.addOrUpdateProduct(
        _normalRestoreProduct('Current product before restore'),
      );
      await fixture.store.commerce.addOrUpdateCustomer(
        Customer(
          id: customerId,
          name: 'Preserved unselected customer',
          phone: '555-0172',
          address: 'Normal witness address',
        ),
      );

      await fixture.store.recovery.importBackupJson(
        backup,
        selectedSectionIds: const <String>{'products'},
      );
      final sequenceAfterImport = fixture.store.sync.sequence;
      var activeHostSyncCalls = 0;
      var observedProductAtSync = '';
      var observedDurableProductAtSync = '';
      Future<UnifiedSyncResult> controlledActiveHostSync() async {
        activeHostSyncCalls++;
        observedProductAtSync = fixture.store.catalog
                .productById('r17-a05-aux070-normal-product')
                ?.name ??
            '';
        final durableProducts = await BusinessSqliteStore.readProducts(
          fixture.database,
        );
        observedDurableProductAtSync = durableProducts
            .singleWhere((product) =>
                product.id == 'r17-a05-aux070-normal-product')
            .name;
        return const UnifiedSyncResult(
          ok: true,
          message: 'Controlled active Direct Host syncNow returned.',
        );
      }

      SyncDiagnosticsLog.clearSyncTrace();
      await SettingsBackupActions.publishImportedSnapshotToActiveTransport(
        fixture.store,
        runActiveSync: controlledActiveHostSync,
      );

      expect(activeHostSyncCalls, 1);
      expect(observedProductAtSync, 'Archived expected product');
      expect(observedDurableProductAtSync, 'Archived expected product');
      expect(fixture.store.runtime.identity.storeId, storeId);
      expect(fixture.store.runtime.identity.activeSyncTransportNormalized, 'direct');
      expect(fixture.store.sync.sequence, sequenceAfterImport);
      final durableCustomers = await BusinessSqliteStore.readCustomers(
        fixture.database,
      );
      expect(
        durableCustomers.singleWhere((customer) => customer.id == customerId).name,
        'Preserved unselected customer',
      );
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
      expect(
        SyncDiagnosticsLog.syncTraceLines.any((line) =>
            line.contains('peer') || line.contains('acknowledged')),
        isFalse,
      );
    },
  );
}
