import 'dart:convert';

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
    'replaying customer deletion keeps one soft-deleted row and one delete event',
    () async {
      const customerId = 'm01-w1-customer-delete-replay';
      const unrelatedCustomerId = 'm01-w1-customer-delete-unrelated';
      await store.commerce.addOrUpdateCustomer(
        const Customer(
          id: customerId,
          name: 'W1 Customer Delete Replay',
          phone: '555-3011',
          address: 'Replay delete address',
        ),
      );
      await store.commerce.addOrUpdateCustomer(
        const Customer(
          id: unrelatedCustomerId,
          name: 'Unrelated Customer Retained',
          phone: '555-3012',
          address: 'Unrelated customer address',
        ),
      );

      await store.commerce.deleteCustomer(customerId);
      await store.commerce.deleteCustomer(customerId);

      final db = SqliteMigrationManager.database!;
      final customers = await db.customSelect(
        'SELECT id, deleted_at FROM customers WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(customerId)],
      ).get();
      expect(customers, hasLength(1));
      expect(customers.single.read<String>('id'), customerId);
      expect(customers.single.read<String>('deleted_at'), isNotEmpty);

      final deleteEvents = await db.customSelect(
        "SELECT entity_id, operation, payload_json FROM sync_events "
        "WHERE entity_type = 'customer' AND entity_id = ? AND operation = 'delete'",
        variables: <Variable<Object>>[Variable<String>(customerId)],
      ).get();
      expect(deleteEvents, hasLength(1));
      final unrelated = await db.customSelect(
        'SELECT name, phone, address FROM customers WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(unrelatedCustomerId)],
      ).getSingle();
      expect(unrelated.read<String>('name'), 'Unrelated Customer Retained');
      expect(unrelated.read<String>('phone'), '555-3012');
      expect(unrelated.read<String>('address'), 'Unrelated customer address');
      for (final event in deleteEvents) {
        expect(event.read<String>('entity_id'), customerId);
        expect(event.read<String>('operation'), 'delete');
        final payload = jsonDecode(event.read<String>('payload_json'))
            as Map<String, dynamic>;
        expect(payload['id'], customerId);
        expect(payload['deletedAt'], isNotEmpty);
      }
    },
  );
}
