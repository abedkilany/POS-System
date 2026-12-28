import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/sale_item.dart';
import 'package:ventio/models/purchase_item.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'posted snapshot backfill rolls memory and SQLite back after a later purchase failure',
    () async {
      final original = await support.readyPhase5SqliteStore();
      await original.catalog.addOrUpdateProduct(support.phase5Product(
        id: 'r12-aux068-product',
        code: 'R12-AUX068',
        name: 'Snapshot backfill fixture',
        stock: 20,
        price: 10,
        cost: 4,
      ));
      final sale = await original.commerce.createSale(
        customerId: 'r12-aux068-customer',
        customerName: 'Snapshot backfill customer',
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        items: const <SaleItem>[
          SaleItem(
            productId: 'r12-aux068-product',
            productName: 'Snapshot backfill fixture',
            quantity: 1,
            unitPrice: 10,
          ),
        ],
      );
      final purchase = await original.commerce.createPurchase(
        supplierId: 'r12-aux068-supplier',
        supplierName: 'Snapshot backfill supplier',
        receiveNow: true,
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        items: const <PurchaseItem>[
          PurchaseItem(
            productId: 'r12-aux068-product',
            productName: 'Snapshot backfill fixture',
            quantity: 1,
            unitCost: 4,
          ),
        ],
      );

      final originalDb = SqliteMigrationManager.database!;
      await originalDb.customStatement(
        "UPDATE sales SET posted_snapshot_json = '' WHERE id = '${sale.id}'",
      );
      await originalDb.customStatement(
        "UPDATE purchases SET posted_snapshot_json = '' WHERE id = '${purchase.id}'",
      );
      await support.shutdownPhase5SqliteStoreForTesting();

      final persistence =
          await SqliteMigrationManager.initializeFromExistingSqliteIfValidated();
      expect(persistence.sqliteFoundationReady, isTrue);
      await LocalDatabaseService.useSqliteDatabaseForTesting(
        SqliteMigrationManager.database!,
      );
      final restarted = AppStore();
      addTearDown(() async {
        await restarted.runtime.prepareForShutdown();
        restarted.dispose();
      });
      await restarted.runtime.initialize(hydrateHeavyData: false);

      final db = SqliteMigrationManager.database!;
      Future<List<Map<String, Object?>>> durableEffects() async {
        final sales = await db.customSelect(
          'SELECT * FROM sales WHERE id = ?',
          variables: <Variable<Object>>[Variable<String>(sale.id)],
        ).get();
        final purchases = await db.customSelect(
          'SELECT * FROM purchases WHERE id = ?',
          variables: <Variable<Object>>[Variable<String>(purchase.id)],
        ).get();
        final queue = await db.customSelect(
          'SELECT * FROM sync_queue ORDER BY rowid',
        ).get();
        return <Map<String, Object?>>[
          ...sales.map((row) => Map<String, Object?>.from(row.data)),
          ...purchases.map((row) => Map<String, Object?>.from(row.data)),
          ...queue.map((row) => Map<String, Object?>.from(row.data)),
        ];
      }

      final before = await durableEffects();
      await db.customStatement('''
        CREATE TEMP TRIGGER r12_aux068_abort_purchase_snapshot
        BEFORE UPDATE OF posted_snapshot_json ON purchases
        WHEN NEW.id = '${purchase.id}'
        BEGIN SELECT RAISE(ABORT, 'r12 AUX-068 purchase snapshot rejected'); END
      ''');
      await expectLater(
        restarted.runtime.ensureHeavyDataLoaded(failOnError: true),
        throwsA(predicate<Object>((error) => error
            .toString()
            .contains('r12 AUX-068 purchase snapshot rejected'))),
      );
      expect(await durableEffects(), before);

      final persistedSale = await db.customSelect(
        'SELECT posted_snapshot_json FROM sales WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(sale.id)],
      ).getSingle();
      final persistedPurchase = await db.customSelect(
        'SELECT posted_snapshot_json FROM purchases WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(purchase.id)],
      ).getSingle();
      expect(persistedSale.read<String>('posted_snapshot_json'), '');
      expect(persistedPurchase.read<String>('posted_snapshot_json'), '');
      expect(
        restarted.commerce.sales.singleWhere((item) => item.id == sale.id)
            .postedSnapshot,
        isNull,
      );
      expect(
        restarted.commerce.purchases
            .singleWhere((item) => item.id == purchase.id)
            .postedSnapshot,
        isNull,
      );
    },
  );
}
