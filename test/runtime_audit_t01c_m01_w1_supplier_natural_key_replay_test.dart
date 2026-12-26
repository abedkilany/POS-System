import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/supplier.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  late AppStore store;

  setUp(() async {
    store = await support.readyPhase5SqliteStore();
  });

  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-W01-SUP001-REPLAY-NATURAL-KEY duplicate normalized name is rejected without replay effects',
    () async {
      final database = SqliteMigrationManager.database!;
      const originalId = 'm01-w1-sup001-natural-key-original';
      const replayId = 'm01-w1-sup001-natural-key-replay';
      await store.commerce.addOrUpdateSupplier(const Supplier(
        id: originalId,
        name: 'M01 Natural Key Supplier',
        phone: '555-7102',
        address: 'Natural key address',
        notes: 'same business intent',
      ));

      await expectLater(
        store.commerce.addOrUpdateSupplier(const Supplier(
          id: replayId,
          name: '  m01 natural key supplier  ',
          phone: '555-7102',
          address: 'Natural key address',
          notes: 'same business intent',
        )),
        throwsArgumentError,
      );

      final persisted = await database.customSelect(
        "SELECT id, name, phone, address, notes FROM suppliers "
        "WHERE lower(trim(name)) = 'm01 natural key supplier' "
        "AND deleted_at = ''",
      ).get();
      expect(persisted, hasLength(1));
      expect(persisted.single.read<String>('id'), originalId);
      expect(persisted.single.read<String>('name'), 'M01 Natural Key Supplier');
      expect(persisted.single.read<String>('phone'), '555-7102');
      expect(persisted.single.read<String>('address'), 'Natural key address');
      expect(persisted.single.read<String>('notes'), 'same business intent');

      final cached = store.commerce.suppliers
          .where((item) => item.name.trim().toLowerCase() ==
              'm01 natural key supplier')
          .toList(growable: false);
      expect(cached, hasLength(1));
      expect(cached.single.id, originalId);
      expect(cached.single.phone, '555-7102');

      final replaySyncEvents = await database.customSelect(
        "SELECT id FROM sync_events WHERE entity_type = 'supplier' "
        'AND entity_id = ?',
        variables: <Variable<Object>>[Variable<String>(replayId)],
      ).get();
      expect(replaySyncEvents, isEmpty);
      final originalSyncEvents = await database.customSelect(
        "SELECT operation FROM sync_events WHERE entity_type = 'supplier' "
        'AND entity_id = ?',
        variables: <Variable<Object>>[Variable<String>(originalId)],
      ).get();
      expect(originalSyncEvents, hasLength(1));
      expect(originalSyncEvents.single.read<String>('operation'), 'create');

      final replayAuditRows = await database.customSelect(
        "SELECT id FROM audit_logs WHERE entity_type = 'supplier' "
        'AND entity_id = ?',
        variables: <Variable<Object>>[Variable<String>(replayId)],
      ).get();
      expect(replayAuditRows, isEmpty);
      final replayAppLogs = await database.customSelect(
        "SELECT id FROM app_logs WHERE area = 'suppliers' "
        "AND details LIKE '%supplierId=$replayId%'",
      ).get();
      expect(replayAppLogs, isEmpty);
    },
  );
}
