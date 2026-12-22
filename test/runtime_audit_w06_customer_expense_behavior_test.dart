import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/customer.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Future<int> _customerRows(String where, [List<Object> values = const []]) async {
  final row = await SqliteMigrationManager.database!.customSelect(
    'SELECT COUNT(*) AS n FROM customers $where',
    variables: values.map((value) => Variable<Object>(value)).toList(),
  ).getSingle();
  return (row.data['n'] as num).toInt();
}

Customer _customer(String id, String name) => Customer(
      id: id,
      name: name,
      phone: '555-$id',
      address: 'W06 test address',
    );

void main() {
  late AppStore store;

  setUp(() async {
    store = await support.readyPhase5SqliteStore();
  });

  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-W06-CUS001-INVALID_BOUNDARY blank customer name writes no row',
    () async {
      final before = await _customerRows("WHERE id = 'w06-invalid-customer'");
      await expectLater(
        store.commerce.addOrUpdateCustomer(_customer('w06-invalid-customer', '   ')),
        throwsArgumentError,
      );
      expect(await _customerRows("WHERE id = 'w06-invalid-customer'"), before);
      expect(
        store.commerce.customers.any((item) => item.id == 'w06-invalid-customer'),
        isFalse,
      );
    },
  );

  test(
    'AUD-T01C-W06-CUS001-PERMISSIONS customer creation requires manage permission',
    () async {
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'w06-customer-reader',
          fullName: 'W06 customer reader',
          username: 'w06-customer-reader',
          passwordHash: '',
          roleId: 'w06-customer-reader-role',
        ),
        currentRole: 'W06 customer view only',
        permissions: const <String>{AppPermission.customersView},
        rememberLogin: false,
      );

      await expectLater(
        store.commerce.addOrUpdateCustomer(_customer('w06-denied-customer', 'Denied customer')),
        throwsStateError,
      );
      expect(await _customerRows("WHERE id = 'w06-denied-customer'"), 0);
      expect(
        store.commerce.customers.any((item) => item.id == 'w06-denied-customer'),
        isFalse,
      );
    },
  );

  test(
    'AUD-T01C-W06-CUS001-CONCURRENCY same-name customer creates keep one durable identity',
    () async {
      Future<bool> create(String id) async {
        try {
          await store.commerce.addOrUpdateCustomer(_customer(id, 'W06 Shared Customer'));
          return true;
        } on ArgumentError {
          return false;
        }
      }

      final outcomes = await Future.wait<bool>(<Future<bool>>[
        create('w06-customer-race-a'),
        create('w06-customer-race-b'),
      ]);
      expect(outcomes.where((created) => created), hasLength(1));
      expect(
        await _customerRows("WHERE lower(name) = 'w06 shared customer' AND deleted_at = ''"),
        1,
      );
    },
  );

  test(
    'AUD-T01C-W06-CUS001-SYNC customer create writes one sync event and payload',
    () async {
      await store.commerce.addOrUpdateCustomer(
        _customer('w06-sync-customer', 'W06 Sync Customer'),
      );
      final events = await SqliteMigrationManager.database!.customSelect(
        "SELECT operation, payload_json FROM sync_events WHERE entity_type = 'customer' AND entity_id = ?",
        variables: <Variable<Object>>[Variable<String>('w06-sync-customer')],
      ).get();
      expect(events, hasLength(1));
      expect(events.single.read<String>('operation'), 'create');
      expect(
        events.single.read<String>('payload_json'),
        contains('W06 Sync Customer'),
      );
      expect(await _customerRows("WHERE id = 'w06-sync-customer' AND deleted_at = ''"), 1);
    },
  );

  test(
    'AUD-T01C-W06-CUS003-PHYSICAL_READS_WRITES delete persists a customer tombstone',
    () async {
      await store.commerce.addOrUpdateCustomer(
        _customer('w06-delete-customer', 'W06 Delete Customer'),
      );
      expect(await _customerRows("WHERE id = 'w06-delete-customer' AND deleted_at = ''"), 1);

      await store.commerce.deleteCustomer('w06-delete-customer');

      expect(await _customerRows("WHERE id = 'w06-delete-customer' AND deleted_at <> ''"), 1);
      final events = await SqliteMigrationManager.database!.customSelect(
        "SELECT operation FROM sync_events WHERE entity_type = 'customer' AND entity_id = ?",
        variables: <Variable<Object>>[Variable<String>('w06-delete-customer')],
      ).get();
      expect(events.map((row) => row.read<String>('operation')), contains('delete'));
    },
  );

  test(
    'AUD-T01C-W06-CUS001-FAILURE_ATOMICITY injected customer insert failure leaves durable state unchanged',
    () async {
      final database = SqliteMigrationManager.database!;
      await database.customStatement('''
        CREATE TRIGGER w06_abort_customer_insert
        BEFORE INSERT ON customers
        WHEN NEW.id = 'w06-aborted-customer'
        BEGIN
          SELECT RAISE(ABORT, 'injected W06 customer write failure');
        END
      ''');
      try {
        await expectLater(
          store.commerce.addOrUpdateCustomer(
            _customer('w06-aborted-customer', 'W06 Aborted Customer'),
          ),
          throwsA(anything),
        );
      } finally {
        await database.customStatement(
          'DROP TRIGGER IF EXISTS w06_abort_customer_insert',
        );
      }
      expect(await _customerRows("WHERE id = 'w06-aborted-customer'"), 0);
      expect(
        store.commerce.customers.any((item) => item.id == 'w06-aborted-customer'),
        isFalse,
      );
      expect(
        await database.customSelect(
          "SELECT COUNT(*) AS n FROM sync_events WHERE entity_type = 'customer' AND entity_id = 'w06-aborted-customer'",
        ).getSingle().then((row) => (row.data['n'] as num).toInt()),
        0,
      );
    },
  );
}
