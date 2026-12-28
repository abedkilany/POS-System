import 'dart:io';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/models/catalog_item.dart';
import 'package:ventio/models/product.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

String _source(String path) =>
    File(path).readAsStringSync().replaceAll('\r\n', '\n');

Future<int> _countEvents(String type, String id) async {
  final row = await SqliteMigrationManager.database!.customSelect(
    'SELECT COUNT(*) AS n FROM sync_events WHERE entity_type = ? AND entity_id = ?',
    variables: <Variable<Object>>[
      Variable<String>(type),
      Variable<String>(id),
    ],
  ).getSingle();
  return (row.data['n'] as num).toInt();
}

Future<int> _countPending(String type, String id) async {
  final row = await SqliteMigrationManager.database!.customSelect(
    '''
    SELECT COUNT(*) AS n FROM pending_sync_changes p
    JOIN sync_events e ON e.id = p.event_id
    WHERE e.entity_type = ? AND e.entity_id = ?
    ''',
    variables: <Variable<Object>>[
      Variable<String>(type),
      Variable<String>(id),
    ],
  ).getSingle();
  return (row.data['n'] as num).toInt();
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-R12-A02-W2-PRD012-FA-01 failed unit tombstone restores product reference, catalog state, and outbox',
    () async {
      final store = await support.readyPhase5SqliteStore();
      await store.sync.ensureLoaded();
      final db = SqliteMigrationManager.database!;
      final oldUnit = CatalogItem(
        id: 'r12-unit-old',
        nameEn: 'R12 old unit',
        nameAr: 'الوحدة القديمة',
        code: 'R12-OLD-UNIT',
      );
      final replacement = CatalogItem(
        id: 'r12-unit-new',
        nameEn: 'R12 replacement unit',
        nameAr: 'الوحدة البديلة',
        code: 'R12-NEW-UNIT',
      );
      await store.catalog.addOrUpdateUnit(oldUnit);
      await store.catalog.addOrUpdateUnit(replacement);
      final product = Product(
        id: 'r12-unit-linked-product',
        name: 'R12 linked product',
        code: 'R12-UNIT-PRODUCT',
        price: 2,
        cost: 1,
        stock: 0,
        category: 'General',
        unit: oldUnit.code,
        trackStock: true,
      );
      await store.catalog.addOrUpdateProduct(product);
      final oldUnitEventsBefore = await _countEvents('unit', oldUnit.id);
      final productEventsBefore = await _countEvents('product', product.id);
      final oldUnitPendingBefore = await _countPending('unit', oldUnit.id);
      final productPendingBefore = await _countPending('product', product.id);

      await db.customStatement('''
        CREATE TEMP TRIGGER r12_catalog_unit_delete_failure
        BEFORE UPDATE OF deleted_at ON catalog_units
        WHEN OLD.id = '${oldUnit.id}' AND NEW.deleted_at <> ''
        BEGIN SELECT RAISE(ABORT, 'R12 injected unit tombstone failure'); END
        ''');

      await expectLater(
        store.catalog.replaceAndDeleteCatalogItem(
          type: 'unit',
          item: oldUnit,
          replacement: replacement,
        ),
        throwsA(predicate<Object>((error) =>
            error.toString().contains('R12 injected unit tombstone failure'))),
      );

      expect(store.catalog.productById(product.id)?.unit, oldUnit.code);
      expect(store.catalog.units.where((item) => item.id == oldUnit.id).single.isDeleted, isFalse);
      final durableProduct = await db.customSelect(
        'SELECT unit FROM products WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(product.id)],
      ).getSingle();
      expect(durableProduct.read<String>('unit'), oldUnit.code);
      final durableOldUnit = await db.customSelect(
        'SELECT deleted_at FROM catalog_units WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(oldUnit.id)],
      ).getSingle();
      expect(durableOldUnit.read<String>('deleted_at'), isEmpty);
      expect(await _countEvents('unit', oldUnit.id), oldUnitEventsBefore);
      expect(await _countEvents('product', product.id), productEventsBefore);
      expect(await _countPending('unit', oldUnit.id), oldUnitPendingBefore);
      expect(await _countPending('product', product.id), productPendingBefore);

      await db.customStatement('DROP TRIGGER r12_catalog_unit_delete_failure');
    },
  );

  test('Catalog settings route calls the shared replacement operation', () {
    final pageSource = _source('lib/features/products/products_page_methods_02.dart');
    final dialogSource = _source('lib/features/products/products_page_components_04.dart');
    expect(pageSource, contains('_CatalogManagerDialog(store: widget.store, type: type)'));
    expect(dialogSource, contains('widget.store.catalog.replaceAndDeleteCatalogItem('));
  });
}
