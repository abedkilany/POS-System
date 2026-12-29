import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/models/catalog_item.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Future<int> _eventCount(String type, String entityId) async {
  final row = await SqliteMigrationManager.database!.customSelect(
    'SELECT COUNT(*) AS count FROM sync_events WHERE entity_type = ? AND entity_id = ?',
    variables: <Variable<Object>>[
      Variable<String>(type),
      Variable<String>(entityId),
    ],
  ).getSingle();
  return row.read<int>('count');
}

Future<List<Map<String, Object?>>> _eventOutboxSnapshot(
  String type,
  String entityId,
) async {
  final rows = await SqliteMigrationManager.database!.customSelect(
    '''
    SELECT e.id, e.operation, e.is_synced, p.event_id AS pending_event_id,
           q.change_id AS queue_change_id, q.status AS queue_status,
           q.target AS queue_target
    FROM sync_events e
    LEFT JOIN pending_sync_changes p ON p.event_id = e.id
    LEFT JOIN sync_queue q ON q.change_id = e.id
    WHERE e.entity_type = ? AND e.entity_id = ?
    ORDER BY e.id, q.target
    ''',
    variables: <Variable<Object>>[
      Variable<String>(type),
      Variable<String>(entityId),
    ],
  ).get();
  return rows.map((row) => Map<String, Object?>.from(row.data)).toList();
}

Future<void> _expectOutboxMaterialized(QueryRow event) async {
  final eventId = event.read<String>('id');
  final pending = await SqliteMigrationManager.database!.customSelect(
    'SELECT COUNT(*) AS count FROM pending_sync_changes WHERE event_id = ?',
    variables: <Variable<Object>>[Variable<String>(eventId)],
  ).getSingle();
  final queued = await SqliteMigrationManager.database!.customSelect(
    'SELECT COUNT(*) AS count FROM sync_queue WHERE change_id = ?',
    variables: <Variable<Object>>[Variable<String>(eventId)],
  ).getSingle();
  if (event.read<int>('is_synced') == 1) {
    expect(pending.read<int>('count'), 0);
    expect(queued.read<int>('count'), 0);
  } else {
    expect(pending.read<int>('count'), 1);
    expect(queued.read<int>('count'), greaterThan(0));
  }
}

Future<QueryRow> _event(String type, String entityId, String operation) =>
    SqliteMigrationManager.database!.customSelect(
      '''
      SELECT id, is_synced FROM sync_events
      WHERE entity_type = ? AND entity_id = ? AND operation = ?
      ORDER BY created_at DESC LIMIT 1
      ''',
      variables: <Variable<Object>>[
        Variable<String>(type),
        Variable<String>(entityId),
        Variable<String>(operation),
      ],
    ).getSingle();

void main() {
  test(
    'AUD-T01C-R17-A02-PRD012-FA-01 failed unit replacement keeps product, unit, and outbox preimages before retry',
    () async {
      final store = await support.readyPhase5SqliteStore();
      addTearDown(support.shutdownPhase5SqliteStoreForTesting);
      final db = SqliteMigrationManager.database!;
      final oldUnit = CatalogItem(
        id: 'audit-r17-unit-old',
        nameEn: 'R17 Old Unit',
        nameAr: '',
      );
      final newUnit = CatalogItem(
        id: 'audit-r17-unit-new',
        nameEn: 'R17 New Unit',
        nameAr: '',
      );
      await store.catalog.addOrUpdateUnit(oldUnit);
      await store.catalog.addOrUpdateUnit(newUnit);
      final product = support.phase5Product(
        id: 'audit-r17-unit-product',
        code: 'AUD-R17-UNIT',
        stock: 0,
      ).copyWith(unit: oldUnit.nameEn);
      await store.catalog.addOrUpdateProduct(product);
      final productEventsBefore = await _eventCount('product', product.id);
      final unitEventsBefore = await _eventCount('unit', oldUnit.id);
      final productOutboxBefore = await _eventOutboxSnapshot('product', product.id);
      final unitOutboxBefore = await _eventOutboxSnapshot('unit', oldUnit.id);

      await db.customStatement('''
        CREATE TEMP TRIGGER audit_unit_delete_event_failure
        BEFORE INSERT ON sync_events
        WHEN NEW.entity_type = 'unit'
          AND NEW.entity_id = '${oldUnit.id}'
          AND NEW.operation = 'delete'
        BEGIN SELECT RAISE(ABORT, 'audit unit delete event failure'); END
        ''');
      try {
        await expectLater(
          store.catalog.replaceAndDeleteCatalogItem(
            type: 'unit',
            item: oldUnit,
            replacement: newUnit,
          ),
          throwsA(predicate<Object>((error) =>
              error.toString().contains('audit unit delete event failure'))),
        );
      } finally {
        await db.customStatement('DROP TRIGGER audit_unit_delete_event_failure');
      }

      final cachedProduct = store.catalog.productById(product.id)!;
      expect(cachedProduct.unit, oldUnit.nameEn);
      expect(store.catalog.units.singleWhere((unit) => unit.id == oldUnit.id).isDeleted,
          isFalse);
      final persistedProduct = await db.customSelect(
        'SELECT unit FROM products WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(product.id)],
      ).getSingle();
      final persistedUnit = await db.customSelect(
        'SELECT deleted_at FROM catalog_units WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(oldUnit.id)],
      ).getSingle();
      expect(persistedProduct.read<String>('unit'), oldUnit.nameEn);
      expect(persistedUnit.read<String>('deleted_at'), '');
      expect(await _eventCount('product', product.id), productEventsBefore);
      expect(await _eventCount('unit', oldUnit.id), unitEventsBefore);
      expect(await _eventOutboxSnapshot('product', product.id), productOutboxBefore);
      expect(await _eventOutboxSnapshot('unit', oldUnit.id), unitOutboxBefore);

      await store.catalog.replaceAndDeleteCatalogItem(
        type: 'unit',
        item: oldUnit,
        replacement: newUnit,
      );
      expect(store.catalog.productById(product.id)!.unit, newUnit.nameEn);
      expect(store.catalog.units.singleWhere((unit) => unit.id == oldUnit.id).isDeleted,
          isTrue);
      final productAfterRetry = await db.customSelect(
        'SELECT unit FROM products WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(product.id)],
      ).getSingle();
      final unitAfterRetry = await db.customSelect(
        'SELECT deleted_at FROM catalog_units WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(oldUnit.id)],
      ).getSingle();
      expect(productAfterRetry.read<String>('unit'), newUnit.nameEn);
      expect(unitAfterRetry.read<String>('deleted_at'), isNotEmpty);
      expect(await _eventCount('product', product.id), productEventsBefore + 1);
      expect(await _eventCount('unit', oldUnit.id), unitEventsBefore + 1);
      await _expectOutboxMaterialized(await _event('product', product.id, 'update'));
      await _expectOutboxMaterialized(await _event('unit', oldUnit.id, 'delete'));
    },
  );
}
