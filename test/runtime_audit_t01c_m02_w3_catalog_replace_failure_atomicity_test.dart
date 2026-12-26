import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/models/catalog_item.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

// Candidate only: execution remains NOT_RUN. This pins the indexed catalog
// owner route and checks its in-memory, durable, and queued effects after a
// deterministic failure in the product-row write.
void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M02-W3-PRD-012-FA-01 failed product write exposes split state',
    () async {
      final store = await support.readyPhase5SqliteStore();
      const oldUnit = CatalogItem(
        id: 'm02-w3-prd012-failure-old-unit',
        nameEn: 'M02 W3 Failure Old Unit',
        nameAr: '',
      );
      const replacement = CatalogItem(
        id: 'm02-w3-prd012-failure-replacement-unit',
        nameEn: 'M02 W3 Failure Replacement Unit',
        nameAr: '',
      );
      final product = support
          .phase5Product(
            id: 'm02-w3-prd012-failure-product',
            code: 'M02-W3-PRD012-FAILURE',
            stock: 0,
          )
          .copyWith(unit: oldUnit.nameEn);
      await store.catalog.addOrUpdateUnit(oldUnit);
      await store.catalog.addOrUpdateUnit(replacement);
      await store.catalog.addOrUpdateProduct(product);

      final db = SqliteMigrationManager.database!;
      final productUpdateCountBefore = await db.customSelect(
        "SELECT COUNT(*) AS n FROM pending_sync_changes "
        "WHERE entity_type = 'product' AND entity_id = ? AND operation = 'update'",
        variables: const <Variable<Object>>[
          Variable<String>(product.id),
        ],
      ).getSingle();
      final unitDeleteCountBefore = await db.customSelect(
        "SELECT COUNT(*) AS n FROM pending_sync_changes "
        "WHERE entity_type = 'unit' AND entity_id = ? AND operation = 'delete'",
        variables: const <Variable<Object>>[
          Variable<String>(oldUnit.id),
        ],
      ).getSingle();
      expect(productUpdateCountBefore.read<int>('n'), 0);
      expect(unitDeleteCountBefore.read<int>('n'), 0);

      await db.customStatement('''
        CREATE TEMP TRIGGER w3_reject_prd012_product_update
        BEFORE INSERT ON products
        WHEN NEW.id = '${product.id}' AND NEW.unit = '${replacement.nameEn}'
        BEGIN
          SELECT RAISE(ABORT, 'injected W3 product replacement failure');
        END
      ''');
      try {
        await expectLater(
          store.catalog.replaceAndDeleteCatalogItem(
            type: 'unit',
            item: oldUnit,
            replacement: replacement,
          ),
          throwsA(
            predicate<Object>(
              (error) =>
                  error.toString().contains('injected W3 product replacement failure'),
            ),
          ),
        );
      } finally {
        await db.customStatement(
          'DROP TRIGGER IF EXISTS w3_reject_prd012_product_update',
        );
      }

      // Source-level expectation for the currently unrun candidate: the owner
      // updates its cache before persistence, while _saveDirty starts product,
      // unit, and outbox writes independently. The product trigger should
      // leave its row unchanged while the other writes can still commit.
      expect(store.catalog.productById(product.id)!.unit, replacement.nameEn);
      expect(
        store.catalog.units.singleWhere((item) => item.id == oldUnit.id).isDeleted,
        isTrue,
      );
      final durableProduct = await db.customSelect(
        'SELECT unit FROM products WHERE id = ?',
        variables: const <Variable<Object>>[
          Variable<String>(product.id),
        ],
      ).getSingle();
      final durableOldUnit = await db.customSelect(
        'SELECT deleted_at FROM catalog_units WHERE id = ?',
        variables: const <Variable<Object>>[
          Variable<String>(oldUnit.id),
        ],
      ).getSingle();
      expect(durableProduct.read<String>('unit'), oldUnit.nameEn);
      expect(durableOldUnit.read<String>('deleted_at'), isNotEmpty);

      final productUpdateCountAfter = await db.customSelect(
        "SELECT COUNT(*) AS n FROM pending_sync_changes "
        "WHERE entity_type = 'product' AND entity_id = ? AND operation = 'update'",
        variables: const <Variable<Object>>[
          Variable<String>(product.id),
        ],
      ).getSingle();
      final unitDeleteCountAfter = await db.customSelect(
        "SELECT COUNT(*) AS n FROM pending_sync_changes "
        "WHERE entity_type = 'unit' AND entity_id = ? AND operation = 'delete'",
        variables: const <Variable<Object>>[
          Variable<String>(oldUnit.id),
        ],
      ).getSingle();
      expect(productUpdateCountAfter.read<int>('n'), 1);
      expect(unitDeleteCountAfter.read<int>('n'), 1);
    },
  );
}
