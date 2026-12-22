import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/customer.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test('malformed backup import is rejected without changing saved business data',
      () async {
    final store = await support.readyPhase5SqliteStore();
    await store.catalog.addOrUpdateProduct(
      support.phase5Product(
        id: 'audit-backup-atomic-product',
        code: 'AUD-BACKUP-AT',
        name: 'Current product',
        stock: 0,
        cost: 4,
      ),
    );
    await store.commerce.addOrUpdateCustomer(
      const Customer(
        id: 'audit-backup-atomic-customer',
        name: 'Current customer',
        phone: '',
        address: '',
      ),
    );

    await expectLater(
      store.recovery.importBackupJson('{not-json'),
      throwsFormatException,
    );

    final db = SqliteMigrationManager.database!;
    final products = await BusinessSqliteStore.readProducts(db);
    final customers = await BusinessSqliteStore.readCustomers(db);
    expect(
      products.singleWhere((item) => item.id == 'audit-backup-atomic-product')
          .name,
      'Current product',
    );
    expect(
      customers
          .singleWhere((item) => item.id == 'audit-backup-atomic-customer')
          .name,
      'Current customer',
    );
  });
}
