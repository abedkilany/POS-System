import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/stock_transaction_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/models/customer.dart';
import 'package:ventio/models/warehouse.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  test(
    'selected customer restore preserves current SQLite inventory tables',
    () async {
      final store = await support.readyPhase5SqliteStore();
      addTearDown(support.shutdownPhase5SqliteStoreForTesting);

      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: 'audit-r59-product',
          code: 'AUD-R59',
          stock: 0,
        ),
      );
      await store.commerce.addOrUpdateCustomer(
        Customer(
          id: 'audit-r59-customer',
          name: 'Backup customer',
          phone: '',
          address: '',
        ),
      );

      final identity = store.runtime.identity;
      final stock = StockTransactionService(
        SqliteMigrationManager.database!,
        defaultStoreId: identity.storeId,
        defaultBranchId: identity.branchId,
        deviceId: identity.deviceId,
      );
      await stock.applyDelta(
        storeId: identity.storeId,
        branchId: identity.branchId,
        warehouseId: Warehouse.defaultId,
        productId: 'audit-r59-product',
        delta: 2,
        deviceId: identity.deviceId,
      );
      final fullBackup = await store.recovery.exportBackupJson();

      await store.commerce.addOrUpdateCustomer(
        Customer(
          id: 'audit-r59-customer',
          name: 'Current customer',
          phone: '',
          address: '',
        ),
      );
      await stock.applyDelta(
        storeId: identity.storeId,
        branchId: identity.branchId,
        warehouseId: Warehouse.defaultId,
        productId: 'audit-r59-product',
        delta: 3,
        deviceId: identity.deviceId,
      );

      await store.recovery.importBackupJson(
        fullBackup,
        selectedSectionIds: <String>{'customers'},
      );

      expect(
        store.commerce.customers
            .singleWhere((item) => item.id == 'audit-r59-customer')
            .name,
        'Backup customer',
      );
      final inventory = await SqliteMigrationManager.database!.customSelect(
        '''
        SELECT COALESCE(SUM(quantity), 0) AS quantity
        FROM warehouse_inventory
        WHERE product_id = ? AND store_id = ? AND branch_id = ?
        ''',
        variables: <Variable<Object>>[
          const Variable<String>('audit-r59-product'),
          Variable<String>(identity.storeId),
          Variable<String>(identity.branchId),
        ],
      ).getSingle();
      expect(inventory.read<double>('quantity'), 5);
    },
  );
}
