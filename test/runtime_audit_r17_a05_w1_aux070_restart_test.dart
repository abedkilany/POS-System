import 'dart:io';

import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/direct_sync_settings.dart';
import 'package:ventio/core/sync_unified/sync_unified.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/features/settings/settings_page.dart';
import 'package:ventio/models/app_identity.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/customer.dart';
import 'package:ventio/models/product.dart';
import 'package:ventio/models/user_role.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

Product _restartRestoreProduct(String name) => Product(
      id: 'r17-a05-aux070-restart-product',
      code: 'R17-A05-AUX070-RESTART',
      name: name,
      price: 37,
      cost: 21,
      stock: 0,
      category: 'R17 restart witness',
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'AUX-070.restart: selected restore and Direct Host trigger state survive a fresh file-backed store reopen',
    () async {
      final root = await Directory.systemTemp.createTemp(
        'r17_a05_aux070_restart_',
      );
      addTearDown(() => root.delete(recursive: true));
      final databaseFile = File(
        '${root.path}${Platform.pathSeparator}r17-a05-aux070.sqlite',
      );
      final secureValues = <String, String>{};
      var fixture = await M03Fixture.open(
        file: databaseFile,
        secureStorageValues: secureValues,
      );
      const productId = 'r17-a05-aux070-restart-product';
      const customerId = 'r17-a05-aux070-restart-customer';
      await fixture.store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'r17-a05-w1-aux070-restart-actor',
          fullName: 'R17 AUX-070 restart actor',
          username: 'r17-a05-w1-aux070-restart-actor',
          passwordHash: '',
          roleId: 'r17-a05-w1-aux070-restart-role',
        ),
        currentRole: 'r17-a05-w1-aux070-restart-role',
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
        peerDeviceId: 'r17-a05-aux070-restart-peer',
        setupComplete: true,
      ).save();
      final storeId = fixture.store.runtime.identity.storeId;

      await fixture.store.catalog.addOrUpdateProduct(
        _restartRestoreProduct('Archived restart value'),
      );
      final backup = await fixture.store.recovery.exportBackupJson();
      await fixture.store.catalog.addOrUpdateProduct(
        _restartRestoreProduct('Live restart value'),
      );
      await fixture.store.commerce.addOrUpdateCustomer(
        Customer(
          id: customerId,
          name: 'Unselected restart customer',
          phone: '555-0174',
          address: 'Restart witness address',
        ),
      );
      await fixture.store.recovery.importBackupJson(
        backup,
        selectedSectionIds: const <String>{'products'},
      );
      final generationRow = await fixture.database.customSelect(
        "SELECT value FROM settings WHERE key = 'host_snapshot_generation_v1'",
      ).getSingle();
      final generationBefore = generationRow.read<String>('value');
      final restoreEventBefore = await fixture.database.customSelect(
        "SELECT id, payload_json, sequence FROM sync_events "
        "WHERE entity_type = 'system' AND operation = 'restore_snapshot_ready'",
      ).getSingle();
      var activeHostCalls = 0;
      Future<UnifiedSyncResult> controlledActiveHostDispatch() async {
        activeHostCalls++;
        expect(
          fixture.store.catalog.productById(productId)?.name,
          'Archived restart value',
        );
        return const UnifiedSyncResult(
          ok: true,
          message: 'Controlled active Host syncNow returned.',
        );
      }
      await SettingsBackupActions.publishImportedSnapshotToActiveTransport(
        fixture.store,
        runActiveSync: controlledActiveHostDispatch,
      );
      expect(activeHostCalls, 1);
      await fixture.close();

      fixture = await M03Fixture.open(
        file: databaseFile,
        secureStorageValues: secureValues,
      );
      expect(fixture.store.runtime.identity.storeId, storeId);
      expect(fixture.store.runtime.identity.activeSyncTransportNormalized, 'direct');
      expect(DirectSyncSettings.load().isConfigured, isTrue);
      expect(fixture.store.catalog.productById(productId)?.name,
          'Archived restart value');
      expect(
        fixture.store.commerce.customers
            .singleWhere((customer) => customer.id == customerId)
            .name,
        'Unselected restart customer',
      );
      final durableProducts = await BusinessSqliteStore.readProducts(
        fixture.database,
      );
      expect(
        durableProducts.singleWhere((product) => product.id == productId).name,
        'Archived restart value',
      );
      final durableCustomers = await BusinessSqliteStore.readCustomers(
        fixture.database,
      );
      expect(
        durableCustomers.singleWhere((customer) => customer.id == customerId).name,
        'Unselected restart customer',
      );
      final generationAfter = await fixture.database.customSelect(
        "SELECT value FROM settings WHERE key = 'host_snapshot_generation_v1'",
      ).getSingle();
      expect(generationAfter.read<String>('value'), generationBefore);
      final restoreEventAfter = await fixture.database.customSelect(
        "SELECT id, payload_json, sequence FROM sync_events "
        "WHERE entity_type = 'system' AND operation = 'restore_snapshot_ready'",
      ).getSingle();
      expect(restoreEventAfter.data, restoreEventBefore.data);
    },
  );
}
