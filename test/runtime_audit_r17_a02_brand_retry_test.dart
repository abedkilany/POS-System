import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/models/catalog_item.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Future<List<QueryRow>> _brandEvents(String brandId) =>
    SqliteMigrationManager.database!.customSelect(
      '''
      SELECT id, operation, payload_json
      FROM sync_events
      WHERE entity_type = 'brand' AND entity_id = ?
      ORDER BY sequence, id
      ''',
      variables: <Variable<Object>>[Variable<String>(brandId)],
    ).get();

Future<int> _brandRows(String brandId) async {
  final row = await SqliteMigrationManager.database!.customSelect(
    "SELECT COUNT(*) AS count FROM catalog_brands WHERE id = ? AND deleted_at = ''",
    variables: <Variable<Object>>[Variable<String>(brandId)],
  ).getSingle();
  return row.read<int>('count');
}

void main() {
  test(
    'AUD-T01C-R17-A02-PRD007-RI-01 brand create intent replays once and a second intent creates another brand',
    () async {
      final store = await support.readyPhase5SqliteStore();
      addTearDown(support.shutdownPhase5SqliteStoreForTesting);
      final first = CatalogItem(
        id: 'audit-r17-brand-one',
        nameEn: 'R17 Brand One',
        nameAr: 'علامة ر17 الأولى',
      );
      const firstRequest = 'audit-r17-brand-request-one';

      await store.catalog.addOrUpdateBrand(first, requestId: firstRequest);
      await store.catalog.addOrUpdateBrand(first, requestId: firstRequest);
      expect(await _brandRows(first.id), 1);
      final firstEvents = await _brandEvents(first.id);
      expect(firstEvents, hasLength(1));
      expect(firstEvents.single.read<String>('operation'), 'create');

      await expectLater(
        store.catalog.addOrUpdateBrand(
          first.copyWith(nameEn: 'Different brand under same request'),
          requestId: firstRequest,
        ),
        throwsStateError,
      );
      expect(await _brandRows(first.id), 1);
      expect(await _brandEvents(first.id), hasLength(1));

      final second = CatalogItem(
        id: 'audit-r17-brand-two',
        nameEn: 'R17 Brand Two',
        nameAr: 'علامة ر17 الثانية',
      );
      await store.catalog.addOrUpdateBrand(second, requestId: second.id);
      expect(await _brandRows(second.id), 1);
      final secondEvents = await _brandEvents(second.id);
      expect(secondEvents, hasLength(1));
      expect(secondEvents.single.read<String>('operation'), 'create');
    },
  );
}
