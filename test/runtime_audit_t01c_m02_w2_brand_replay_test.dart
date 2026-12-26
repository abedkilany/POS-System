import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/models/catalog_item.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

// Evidence status: NOT_RUN. Replaying a brand identity keeps one SQLite row
// but records both the create and the replay update in the sync outbox.
void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M02-W2-PRD-007-RI-01 replaying same brand identity preserves one durable row and records both sync effects',
    () async {
      final store = await support.readyPhase5SqliteStore();
      await store.sync.ensureLoaded();
      final brand = CatalogItem(
        id: 'm02-w2-brand-replay',
        nameEn: 'M02 W2 Replay Brand',
        nameAr: 'علامة إعادة المحاولة',
      );
      final db = SqliteMigrationManager.database!;
      final eventCountBefore = await db.customSelect(
        "SELECT COUNT(*) AS n FROM sync_events "
        "WHERE entity_type = 'brand' AND entity_id = ?",
        variables: const <Variable<Object>>[
          Variable<String>('m02-w2-brand-replay'),
        ],
      ).getSingle();

      await store.catalog.addOrUpdateBrand(brand);
      await store.catalog.addOrUpdateBrand(brand);

      final durableBrands = await db.customSelect(
        "SELECT id, name_en, name_ar FROM catalog_brands "
        "WHERE id = ? AND deleted_at = ''",
        variables: const <Variable<Object>>[
          Variable<String>('m02-w2-brand-replay'),
        ],
      ).get();
      expect(durableBrands, hasLength(1));
      expect(durableBrands.single.read<String>('name_en'), brand.nameEn);
      expect(durableBrands.single.read<String>('name_ar'), brand.nameAr);

      final events = await db.customSelect(
        "SELECT operation, payload_json FROM sync_events "
        "WHERE entity_type = 'brand' AND entity_id = ? ORDER BY sequence",
        variables: const <Variable<Object>>[
          Variable<String>('m02-w2-brand-replay'),
        ],
      ).get();
      expect(events.length - eventCountBefore.read<int>('n'), 2);
      final replayEvents = events
          .skip(eventCountBefore.read<int>('n'))
          .toList(growable: false);
      expect(
        replayEvents.map((event) => event.read<String>('operation')),
        <String>['create', 'update'],
      );
      for (final event in replayEvents) {
        final payload =
            jsonDecode(event.read<String>('payload_json')) as Map<String, dynamic>;
        expect(payload['id'], brand.id);
        expect(payload['nameEn'], brand.nameEn);
        expect(payload['nameAr'], brand.nameAr);
      }
      expect(
        store.catalog.brands.where((item) => item.id == brand.id),
        hasLength(1),
      );
    },
  );
}
