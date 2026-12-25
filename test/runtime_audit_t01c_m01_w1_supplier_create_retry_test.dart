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
    'SUP-001.retry_idempotency identical successful replay emits a supplier update event',
    () async {
      final database = SqliteMigrationManager.database!;
      const supplierId = 'm01-w1-sup001-retry';
      await database.customStatement('''
        CREATE TRIGGER m01_w1_abort_supplier_retry BEFORE INSERT ON suppliers
        WHEN NEW.id = '$supplierId'
        BEGIN SELECT RAISE(ABORT, 'injected transient supplier create failure'); END
      ''');
      try {
        await expectLater(
          store.commerce.addOrUpdateSupplier(const Supplier(
            id: supplierId,
            name: 'M01 W1 Retry Supplier',
            phone: '555-7101',
            address: 'W1 retry address',
            notes: 'same payload on every attempt',
          )),
          throwsA(anything),
        );
      } finally {
        await database.customStatement(
          'DROP TRIGGER IF EXISTS m01_w1_abort_supplier_retry',
        );
      }

      await store.commerce.addOrUpdateSupplier(const Supplier(
        id: supplierId,
        name: 'M01 W1 Retry Supplier',
        phone: '555-7101',
        address: 'W1 retry address',
        notes: 'same payload on every attempt',
      ));

      await store.commerce.addOrUpdateSupplier(const Supplier(
        id: supplierId,
        name: 'M01 W1 Retry Supplier',
        phone: '555-7101',
        address: 'W1 retry address',
        notes: 'same payload on every attempt',
      ));

      final rows = await database.customSelect(
        'SELECT id, name, phone, deleted_at FROM suppliers WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(supplierId)],
      ).get();
      expect(rows, hasLength(1));
      expect(rows.single.read<String>('name'), 'M01 W1 Retry Supplier');
      expect(rows.single.read<String>('phone'), '555-7101');
      expect(rows.single.read<String>('deleted_at'), isEmpty);
      expect(
        store.commerce.suppliers.where((item) => item.id == supplierId),
        hasLength(1),
      );
      final events = await database.customSelect(
        "SELECT operation FROM sync_events WHERE entity_type = 'supplier' "
        'AND entity_id = ?',
        variables: <Variable<Object>>[
          Variable<String>(supplierId),
        ],
      ).get();
      expect(events, hasLength(2));
      expect(
        events.map((row) => row.read<String>('operation')),
        unorderedEquals(<String>['create', 'update']),
      );
    },
  );
}
