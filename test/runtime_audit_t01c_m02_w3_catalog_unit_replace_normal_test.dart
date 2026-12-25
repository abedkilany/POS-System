import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/catalog_item.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M02-W3-PRD-012-N-01 replacement unit removes old catalog reference',
    () async {
      final store = await support.readyPhase5SqliteStore();
      final oldUnit = CatalogItem(
        id: 'm02-w3-unit-old',
        nameEn: 'M02 Old Unit',
        nameAr: 'قديم',
      );
      final replacement = CatalogItem(
        id: 'm02-w3-unit-replacement',
        nameEn: 'M02 Replacement Unit',
        nameAr: 'جديد',
      );
      const productId = 'm02-w3-unit-linked-product';
      await store.catalog.addOrUpdateUnit(oldUnit);
      await store.catalog.addOrUpdateUnit(replacement);
      await store.catalog.addOrUpdateProduct(support.phase5Product(
        id: productId,
        code: 'M02-W3-UNIT-REPLACE',
        stock: 0,
      ).copyWith(unit: oldUnit.nameEn));

      await store.catalog.replaceAndDeleteCatalogItem(
        type: 'unit',
        item: oldUnit,
        replacement: replacement,
      );

      expect(store.catalog.productById(productId)!.unit, replacement.nameEn);
      expect(
        store.catalog.units.singleWhere((item) => item.id == oldUnit.id).isDeleted,
        isTrue,
      );
      final db = SqliteMigrationManager.database!;
      final productRow = await db.customSelect(
        'SELECT id, unit FROM products WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(productId)],
      ).getSingle();
      expect(productRow.read<String>('id'), productId);
      expect(productRow.read<String>('unit'), replacement.nameEn);
      final oldUnitRow = await db.customSelect(
        'SELECT id, deleted_at FROM catalog_units WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(oldUnit.id)],
      ).getSingle();
      expect(oldUnitRow.read<String>('id'), oldUnit.id);
      expect(oldUnitRow.read<String>('deleted_at'), isNotEmpty);
      final replacementRow = await db.customSelect(
        'SELECT id, name_en, deleted_at FROM catalog_units WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(replacement.id)],
      ).getSingle();
      expect(replacementRow.read<String>('id'), replacement.id);
      expect(replacementRow.read<String>('name_en'), replacement.nameEn);
      expect(replacementRow.read<String>('deleted_at'), isEmpty);
    },
  );

  test(
    'AUD-T01C-M02-W3-PRD-012-I-01 used unit cannot be deleted without replacement',
    () async {
      final store = await support.readyPhase5SqliteStore();
      final unit = CatalogItem(
        id: 'm02-w3-unit-reject-delete',
        nameEn: 'M02 Used Unit',
        nameAr: 'وحدة',
      );
      const productId = 'm02-w3-unit-reject-product';
      await store.catalog.addOrUpdateUnit(unit);
      await store.catalog.addOrUpdateProduct(support.phase5Product(
        id: productId,
        code: 'M02-W3-UNIT-REJECT',
        stock: 0,
      ).copyWith(unit: unit.nameEn));

      await expectLater(
        store.catalog.replaceAndDeleteCatalogItem(type: 'unit', item: unit),
        throwsStateError,
      );

      expect(store.catalog.productById(productId)!.unit, unit.nameEn);
      expect(
        store.catalog.units.singleWhere((item) => item.id == unit.id).isDeleted,
        isFalse,
      );
      final db = SqliteMigrationManager.database!;
      final productRow = await db.customSelect(
        'SELECT id, unit FROM products WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(productId)],
      ).getSingle();
      expect(productRow.read<String>('id'), productId);
      expect(productRow.read<String>('unit'), unit.nameEn);
      final unitRow = await db.customSelect(
        'SELECT id, name_en, deleted_at FROM catalog_units WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(unit.id)],
      ).getSingle();
      expect(unitRow.read<String>('id'), unit.id);
      expect(unitRow.read<String>('name_en'), unit.nameEn);
      expect(unitRow.read<String>('deleted_at'), isEmpty);
    },
  );
}
