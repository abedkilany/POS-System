import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/maintenance/product_cost_repair_service.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M02-W3-AUX-015-I-01 cost repair rejects a missing authoritative database before changing cache',
    () async {
      final store = await support.readyPhase5SqliteStore();
      final product = support.phase5Product(
        id: 'm02-w3-cost-repair-db-boundary',
        code: 'M02-W3-COST-REPAIR-DB',
        stock: 4,
        cost: 7.25,
      );
      await store.catalog.addOrUpdateProduct(product);
      final before = store.catalog.productById(product.id)!;

      await support.shutdownPhase5SqliteStoreForTesting();
      expect(SqliteMigrationManager.database, isNull);
      expect(LocalDatabaseService.isSqliteAuthoritative, isFalse);
      await expectLater(
        ProductCostRepairService(store).repair(),
        throwsStateError,
      );
      final after = store.catalog.productById(product.id)!;
      expect(after.cost, before.cost);
      expect(after.updatedAt, before.updatedAt);
      expect(after.version, before.version);
    },
  );
}
