import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/customer.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  late AppStore store;

  setUp(() async {
    store = await support.readyPhase5SqliteStore();
  });

  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'replaying the same customer edit keeps one identity row and records both updates',
    () async {
      const customerId = 'm01-w1-customer-edit-replay';
      await store.commerce.addOrUpdateCustomer(
        Customer(
          id: customerId,
          name: 'W1 Customer Before Replay',
          phone: '555-1001',
          address: 'Old replay address',
        ),
      );
      final existing = store.commerce.customers.singleWhere(
        (customer) => customer.id == customerId,
      );
      final replayedEdit = existing.copyWith(
        name: 'W1 Customer After Replay',
        phone: '555-2001',
        address: 'Replay address',
      );

      await store.commerce.addOrUpdateCustomer(replayedEdit);
      await store.commerce.addOrUpdateCustomer(replayedEdit);

      final db = SqliteMigrationManager.database!;
      final customers = await db.customSelect(
        'SELECT id, name, phone, address FROM customers WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(customerId)],
      ).get();
      expect(customers, hasLength(1));
      expect(customers.single.read<String>('id'), customerId);
      expect(customers.single.read<String>('name'), 'W1 Customer After Replay');
      expect(customers.single.read<String>('phone'), '555-2001');
      expect(customers.single.read<String>('address'), 'Replay address');

      final updateEvents = await db.customSelect(
        "SELECT entity_id, operation FROM sync_events "
        "WHERE entity_type = 'customer' AND entity_id = ? AND operation = 'update'",
        variables: <Variable<Object>>[Variable<String>(customerId)],
      ).get();
      expect(updateEvents, hasLength(2));
      expect(
        updateEvents.map((row) => row.read<String>('entity_id')),
        everyElement(customerId),
      );
      expect(
        updateEvents.map((row) => row.read<String>('operation')),
        everyElement('update'),
      );
    },
  );
}
