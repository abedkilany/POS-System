import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/supplier.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Supplier _supplier(String id, String name, {String phone = '555-1000'}) => Supplier(
      id: id,
      name: name,
      phone: phone,
      address: 'W08 supplier address',
      notes: 'W08 supplier note',
    );

Future<int> _supplierRows(String where, [List<Object> values = const []]) async {
  final row = await SqliteMigrationManager.database!.customSelect(
    'SELECT COUNT(*) AS n FROM suppliers $where',
    variables: values.map((value) => Variable<Object>(value)).toList(),
  ).getSingle();
  return (row.data['n'] as num).toInt();
}

void main() {
  late AppStore store;

  setUp(() async {
    store = await support.readyPhase5SqliteStore();
  });

  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-W08-SUP001-INVALID_BOUNDARY blank supplier name writes no row',
    () async {
      await expectLater(
        store.commerce.addOrUpdateSupplier(_supplier('w08-blank-supplier', '  ')),
        throwsArgumentError,
      );
      expect(await _supplierRows("WHERE id = 'w08-blank-supplier'"), 0);
      expect(store.commerce.suppliers.any((item) => item.id == 'w08-blank-supplier'), isFalse);
    },
  );

  test(
    'AUD-T01C-W08-SUP001-PERMISSIONS view-only role cannot create supplier',
    () async {
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'w08-supplier-reader',
          fullName: 'W08 supplier reader',
          username: 'w08-supplier-reader',
          passwordHash: '',
          roleId: 'w08-supplier-reader-role',
        ),
        currentRole: 'W08 supplier view only',
        permissions: const <String>{AppPermission.suppliersView},
        rememberLogin: false,
      );
      await expectLater(
        store.commerce.addOrUpdateSupplier(_supplier('w08-denied-supplier', 'Denied Supplier')),
        throwsStateError,
      );
      expect(await _supplierRows("WHERE id = 'w08-denied-supplier'"), 0);
      expect(store.commerce.suppliers.any((item) => item.id == 'w08-denied-supplier'), isFalse);
    },
  );

  test(
    'AUD-T01C-W08-SUP001-PHYSICAL_READS_WRITES supplier creation is durable and discoverable',
    () async {
      await store.commerce.addOrUpdateSupplier(_supplier('w08-supplier-create', 'W08 Durable Supplier'));
      final row = await SqliteMigrationManager.database!.customSelect(
        'SELECT name, phone, address FROM suppliers WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>('w08-supplier-create')],
      ).getSingle();
      expect(row.read<String>('name'), 'W08 Durable Supplier');
      expect(row.read<String>('phone'), '555-1000');
      expect(await _supplierRows("WHERE id = 'w08-supplier-create' AND deleted_at = ''"), 1);
      expect(store.commerce.suppliers.any((item) => item.id == 'w08-supplier-create'), isTrue);
    },
  );

  test(
    'AUD-T01C-W08-SUP001-SYNC supplier create persists one sync payload',
    () async {
      await store.commerce.addOrUpdateSupplier(_supplier('w08-supplier-sync', 'W08 Sync Supplier'));
      final events = await SqliteMigrationManager.database!.customSelect(
        "SELECT operation, payload_json FROM sync_events WHERE entity_type = 'supplier' AND entity_id = ?",
        variables: <Variable<Object>>[Variable<String>('w08-supplier-sync')],
      ).get();
      expect(events, hasLength(1));
      expect(events.single.read<String>('operation'), 'create');
      expect(events.single.read<String>('payload_json'), contains('W08 Sync Supplier'));
    },
  );

  test(
    'AUD-T01C-W08-SUP001-CONCURRENCY concurrent same-name creates keep one supplier identity',
    () async {
      Future<bool> create(String id) async {
        try {
          await store.commerce.addOrUpdateSupplier(_supplier(id, 'W08 Shared Supplier'));
          return true;
        } on ArgumentError {
          return false;
        }
      }
      final results = await Future.wait<bool>(<Future<bool>>[
        create('w08-supplier-race-a'),
        create('w08-supplier-race-b'),
      ]);
      expect(results.where((created) => created), hasLength(1));
      expect(await _supplierRows("WHERE lower(name) = 'w08 shared supplier' AND deleted_at = ''"), 1);
    },
  );

  test(
    'AUD-T01C-W08-SUP001-FAILURE_ATOMICITY rejected supplier insert leaves no row or event',
    () async {
      final database = SqliteMigrationManager.database!;
      await database.customStatement('''
        CREATE TRIGGER w08_abort_supplier_insert BEFORE INSERT ON suppliers
        WHEN NEW.id = 'w08-supplier-abort-create'
        BEGIN SELECT RAISE(ABORT, 'injected W08 supplier create failure'); END
      ''');
      try {
        await expectLater(
          store.commerce.addOrUpdateSupplier(_supplier('w08-supplier-abort-create', 'W08 Abort Create')),
          throwsA(anything),
        );
      } finally {
        await database.customStatement('DROP TRIGGER IF EXISTS w08_abort_supplier_insert');
      }
      expect(await _supplierRows("WHERE id = 'w08-supplier-abort-create'"), 0);
      expect(store.commerce.suppliers.any((item) => item.id == 'w08-supplier-abort-create'), isFalse);
      final events = await database.customSelect(
        "SELECT operation FROM sync_events WHERE entity_type = 'supplier' AND entity_id = 'w08-supplier-abort-create'",
      ).get();
      expect(events, isEmpty);
    },
  );

  test(
    'AUD-T01C-W08-SUP002-PERMISSIONS view-only role cannot edit supplier',
    () async {
      await store.commerce.addOrUpdateSupplier(_supplier('w08-protected-supplier', 'W08 Protected Supplier'));
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'w08-supplier-edit-reader',
          fullName: 'W08 supplier edit reader',
          username: 'w08-supplier-edit-reader',
          passwordHash: '',
          roleId: 'w08-supplier-edit-reader-role',
        ),
        currentRole: 'W08 supplier view only',
        permissions: const <String>{AppPermission.suppliersView},
        rememberLogin: false,
      );
      await expectLater(
        store.commerce.addOrUpdateSupplier(_supplier('w08-protected-supplier', 'W08 Forbidden Edit', phone: '555-bad')),
        throwsStateError,
      );
      final row = await SqliteMigrationManager.database!.customSelect(
        'SELECT name, phone FROM suppliers WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>('w08-protected-supplier')],
      ).getSingle();
      expect(row.read<String>('name'), 'W08 Protected Supplier');
      expect(row.read<String>('phone'), '555-1000');
    },
  );

  test(
    'AUD-T01C-W08-SUP002-PHYSICAL_READS_WRITES supplier edit updates durable contact fields',
    () async {
      await store.commerce.addOrUpdateSupplier(_supplier('w08-supplier-edit', 'W08 Before Edit'));
      await store.commerce.addOrUpdateSupplier(_supplier('w08-supplier-edit', 'W08 After Edit', phone: '555-2000'));
      final row = await SqliteMigrationManager.database!.customSelect(
        'SELECT name, phone, address FROM suppliers WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>('w08-supplier-edit')],
      ).getSingle();
      expect(row.read<String>('name'), 'W08 After Edit');
      expect(row.read<String>('phone'), '555-2000');
      expect(row.read<String>('address'), 'W08 supplier address');
      expect(await _supplierRows("WHERE id = 'w08-supplier-edit'"), 1);
    },
  );

  test(
    'AUD-T01C-W08-SUP002-SYNC supplier edit records one update payload',
    () async {
      await store.commerce.addOrUpdateSupplier(_supplier('w08-supplier-edit-sync', 'W08 Before Sync Edit'));
      await store.commerce.addOrUpdateSupplier(_supplier('w08-supplier-edit-sync', 'W08 After Sync Edit', phone: '555-3000'));
      final events = await SqliteMigrationManager.database!.customSelect(
        "SELECT operation, payload_json FROM sync_events WHERE entity_type = 'supplier' AND entity_id = ? ORDER BY rowid",
        variables: <Variable<Object>>[Variable<String>('w08-supplier-edit-sync')],
      ).get();
      expect(events.map((row) => row.read<String>('operation')), <String>['create', 'update']);
      expect(events.last.read<String>('payload_json'), contains('W08 After Sync Edit'));
    },
  );
}
