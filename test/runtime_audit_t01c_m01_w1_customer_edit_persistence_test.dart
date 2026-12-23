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
    'customer edit persists one stable identity row with the submitted fields',
    () async {
      const customerId = 'm01-w1-customer-edit-persisted';
      await store.commerce.addOrUpdateCustomer(
        Customer(
          id: customerId,
          name: 'W1 Customer Before Edit',
          phone: '555-1000',
          address: 'Old W1 address',
        ),
      );
      expect(store.commerce.resolveCustomerName(customerId),
          'W1 Customer Before Edit');
      final original = store.commerce.customers.singleWhere(
        (customer) => customer.id == customerId,
      );
      await store.commerce.addOrUpdateCustomer(
        original.copyWith(
          name: '  W1 Customer After Edit  ',
          phone: '555-2000',
          address: 'New W1 address',
        ),
      );

      final db = SqliteMigrationManager.database!;
      final rows = await db.customSelect(
        'SELECT id, name, phone, address FROM customers WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(customerId)],
      ).get();
      expect(rows, hasLength(1));
      expect(rows.single.read<String>('id'), customerId);
      expect(rows.single.read<String>('name'), 'W1 Customer After Edit');
      expect(rows.single.read<String>('phone'), '555-2000');
      expect(rows.single.read<String>('address'), 'New W1 address');
      expect(store.commerce.resolveCustomerName(customerId),
          'W1 Customer After Edit');
      final updateEvents = await db.customSelect(
        "SELECT entity_id, operation FROM sync_events "
        "WHERE entity_type = 'customer' AND entity_id = ? AND operation = 'update'",
        variables: <Variable<Object>>[Variable<String>(customerId)],
      ).get();
      expect(updateEvents, hasLength(1));
      expect(updateEvents.single.read<String>('entity_id'), customerId);
      expect(updateEvents.single.read<String>('operation'), 'update');
    },
  );
}
