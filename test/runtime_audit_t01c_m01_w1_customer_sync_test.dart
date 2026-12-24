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
    'customer create records one exact durable sync payload',
    () async {
      const customerId = 'm01-w1-customer-sync';
      await store.commerce.addOrUpdateCustomer(
        Customer(
          id: customerId,
          name: 'W1 Sync Customer',
          phone: '555-5100',
          address: '51 W1 Sync Road',
        ),
      );

      final events = await SqliteMigrationManager.database!.customSelect(
        "SELECT entity_type, entity_id, operation, payload_json "
        "FROM sync_events WHERE entity_type = 'customer' AND entity_id = ?",
        variables: <Variable<Object>>[Variable<String>(customerId)],
      ).get();
      expect(events, hasLength(1));
      expect(events.single.read<String>('entity_type'), 'customer');
      expect(events.single.read<String>('entity_id'), customerId);
      expect(events.single.read<String>('operation'), 'create');
      final payload = jsonDecode(events.single.read<String>('payload_json'))
          as Map<String, dynamic>;
      expect(payload['id'], customerId);
      expect(payload['name'], 'W1 Sync Customer');
      expect(payload['phone'], '555-5100');
      expect(payload['address'], '51 W1 Sync Road');
      expect(payload['syncStatus'], isNotEmpty);
    },
  );
}
