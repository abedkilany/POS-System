import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/catalog_item.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test('AUD-T01C-M02-W2-PRD-007-N-01 creating a brand persists its catalog row',
      () async {
    final AppStore store = await support.readyPhase5SqliteStore();
    final brand = CatalogItem(
      id: 'm02-w2-brand-create',
      nameEn: 'M02 Evidence Brand',
      nameAr: 'ماركة دليل M02',
    );

    await store.catalog.addOrUpdateBrand(brand);

    final inMemory = store.catalog.brands.singleWhere((item) => item.id == brand.id);
    expect(inMemory.nameEn, brand.nameEn);
    expect(inMemory.nameAr, brand.nameAr);
    final row = await SqliteMigrationManager.database!.customSelect(
      'SELECT id, entity_type, sync_status, name_en, name_ar '
      'FROM catalog_brands WHERE id = ?',
      variables: <Variable<Object>>[Variable<String>(brand.id)],
    ).getSingle();
    expect(row.read<String>('id'), brand.id);
    expect(row.read<String>('entity_type'), 'brand');
    expect(row.read<String>('sync_status'), isNotEmpty);
    expect(row.read<String>('name_en'), brand.nameEn);
    expect(row.read<String>('name_ar'), brand.nameAr);
    final durableEvent = await SqliteMigrationManager.database!.customSelect(
      'SELECT payload_json FROM sync_events '
      'WHERE entity_type = ? AND entity_id = ? '
      'ORDER BY sequence DESC LIMIT 1',
      variables: <Variable<Object>>[
        Variable<String>('brand'),
        Variable<String>(brand.id),
      ],
    ).getSingle();
    final payload = jsonDecode(durableEvent.read<String>('payload_json'))
        as Map<String, dynamic>;
    expect(payload['nameEn'], brand.nameEn);
    expect(payload['nameAr'], brand.nameAr);
  });
}
