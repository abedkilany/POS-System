import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/models/catalog_item.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

String _source(String path) =>
    File(path).readAsStringSync().replaceAll('\r\n', '\n');

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-R12-A02-W2-PRD007-RI-01 replay with stable brand identity keeps one durable row and one business event',
    () async {
      final store = await support.readyPhase5SqliteStore();
      await store.sync.ensureLoaded();
      final db = SqliteMigrationManager.database!;
      final brand = CatalogItem(
        id: 'r12-w2-brand-replay',
        nameEn: 'R12 W2 Replay Brand',
        nameAr: 'علامة إعادة المحاولة',
      );

      await store.catalog.addOrUpdateBrand(brand);
      await store.catalog.addOrUpdateBrand(brand);

      final rows = await db.customSelect(
        "SELECT id, name_en, name_ar FROM catalog_brands "
        "WHERE id = ? AND deleted_at = ''",
        variables: <Variable<Object>>[Variable<String>(brand.id)],
      ).get();
      expect(rows, hasLength(1));
      expect(rows.single.read<String>('name_en'), brand.nameEn);
      expect(rows.single.read<String>('name_ar'), brand.nameAr);

      final events = await db.customSelect(
        "SELECT operation, payload_json FROM sync_events "
        "WHERE entity_type = 'brand' AND entity_id = ? ORDER BY sequence",
        variables: <Variable<Object>>[Variable<String>(brand.id)],
      ).get();
      expect(events, hasLength(1));
      expect(events.single.read<String>('operation'), 'create');
      final payload =
          jsonDecode(events.single.read<String>('payload_json')) as Map<String, dynamic>;
      expect(payload['id'], brand.id);
      expect(payload['nameEn'], brand.nameEn);
      expect(payload['nameAr'], brand.nameAr);
      expect(store.catalog.brands.where((item) => item.id == brand.id), hasLength(1));
    },
  );

  test('Products brand create and edit routes preserve catalog item identity', () {
    final pageSource = _source('lib/features/products/products_page_methods_02.dart');
    final catalogSource =
        _source('lib/features/products/products_page_components_04.dart');
    expect(pageSource, contains('_CatalogManagerDialog(store: widget.store, type: type)'));
    expect(catalogSource, contains('widget.store.catalog.addOrUpdateBrand(item)'));
    expect(catalogSource, contains('id: widget.item?.id ??'));
  });
}
