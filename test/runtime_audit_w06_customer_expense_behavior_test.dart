import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/payment_voucher_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/customer.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;
import 'app_store_workflow_test.dart' as cashFixture;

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
          extraPermissions: <String>{AppPermission.customersView},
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
    'AUD-T01C-W06-CUS003-INVALID_BOUNDARY deleting unknown customer is a durable no-op',
    () async {
      await store.commerce.deleteCustomer('w06-never-created');
      expect(await _customerRows("WHERE id = 'w06-never-created'"), 0);
      final events = await SqliteMigrationManager.database!.customSelect(
        "SELECT operation FROM sync_events WHERE entity_type = 'customer' AND entity_id = 'w06-never-created'",
      ).get();
      expect(events, isEmpty);
      expect(store.commerce.customers.any((item) => item.id == 'w06-never-created'), isFalse);
    },
  );

  test(
    'AUD-T01C-W06-CUS004-CALC unallocated customer receipt reduces receivable by the received amount',
    () async {
      final drawerId = await cashFixture.seedOpenCashDrawerForStore(store);
      final receipt = await PaymentVoucherService(
        SqliteMigrationManager.database!,
      ).createReceipt(
        id: 'w06-unallocated-receipt',
        customerId: 'w06-unallocated-customer',
        customerName: 'W06 Unallocated Customer',
        amount: 30,
        cashLocationId: drawerId,
        cashDrawerSessionId:
            'shift-${store.runtime.identity.storeId.toLowerCase()}',
        deviceId: store.sync.deviceId,
        branchId: store.runtime.identity.branchId,
        storeId: store.runtime.identity.storeId,
        idempotencyKey: 'w06-unallocated-receipt-key',
      );

      expect(receipt.unallocatedAmount, 30);
      final subledger = await SqliteMigrationManager.database!.customSelect(
        "SELECT debit, credit, transaction_type FROM account_transactions WHERE account_type = 'customer' AND account_id = 'w06-unallocated-customer' AND reference_id = 'w06-unallocated-receipt' AND deleted_at = ''",
      ).getSingle();
      expect((subledger.data['debit'] as num).toDouble(), 0);
      expect((subledger.data['credit'] as num).toDouble(), 30);
      expect(subledger.read<String>('transaction_type'), 'paymentReceived');
      final posting = await SqliteMigrationManager.database!.customSelect(
        "SELECT SUM(jl.debit) AS debit, SUM(jl.credit) AS credit FROM journal_entries je JOIN journal_lines jl ON jl.entry_id = je.id WHERE je.reference_type = 'receipt_voucher' AND je.reference_id = 'w06-unallocated-receipt' AND je.status = 'posted' AND je.deleted_at = ''",
      ).getSingle();
      expect((posting.data['debit'] as num).toDouble(), 30);
      expect((posting.data['credit'] as num).toDouble(), 30);
    },
  );

  test(
    'AUD-T01C-W06-CUS004-REVERSAL reversing unallocated receipt restores customer balance',
    () async {
      final drawerId = await cashFixture.seedOpenCashDrawerForStore(store);
      final service = PaymentVoucherService(SqliteMigrationManager.database!);
      await service.createReceipt(
        id: 'w06-receipt-reversal',
        customerId: 'w06-reversal-customer',
        customerName: 'W06 Reversal Customer',
        amount: 22.50,
        cashLocationId: drawerId,
        cashDrawerSessionId:
            'shift-${store.runtime.identity.storeId.toLowerCase()}',
        deviceId: store.sync.deviceId,
        branchId: store.runtime.identity.branchId,
        storeId: store.runtime.identity.storeId,
        idempotencyKey: 'w06-receipt-reversal-key',
      );

      expect(
        await service.reverseReceiptVoucher(
          voucherId: 'w06-receipt-reversal',
          reason: 'W06 reversal fixture',
          deviceId: store.sync.deviceId,
        ),
        isTrue,
      );
      final voucher = await SqliteMigrationManager.database!.customSelect(
        "SELECT status FROM receipt_vouchers WHERE id = 'w06-receipt-reversal'",
      ).getSingle();
      expect(voucher.read<String>('status'), 'reversed');
      final ledger = await SqliteMigrationManager.database!.customSelect(
        "SELECT COALESCE(SUM(debit - credit), 0) AS balance, COUNT(*) AS rows FROM account_transactions WHERE account_type = 'customer' AND account_id = 'w06-reversal-customer' AND deleted_at = ''",
      ).getSingle();
      expect((ledger.data['balance'] as num).toDouble(), 0);
      expect((ledger.data['rows'] as num).toInt(), 2);
    },
  );

  test(
    'AUD-T01C-W06-CUS006-CALC customer ledger projection equals independently summed debit minus credit',
    () async {
      await store.accounting.settleAccountPayment(
        accountType: 'customer',
        accountId: 'w06-ledger-customer',
        accountName: 'W06 Ledger Customer',
        amount: 36.25,
        paymentMethod: 'Bank Transfer',
        idempotencyKey: 'w06-ledger-balance-key',
      );

      final rows = store.accounting.transactionsForAccount(
        'customer',
        'w06-ledger-customer',
      );
      expect(rows, hasLength(1));
      expect(rows.single.credit, 36.25);
      expect(
        store.accounting.accountBalance('customer', 'w06-ledger-customer'),
        -36.25,
      );
      final persisted = await SqliteMigrationManager.database!.customSelect(
        "SELECT COALESCE(SUM(debit - credit), 0) AS balance FROM account_transactions WHERE account_type = 'customer' AND account_id = 'w06-ledger-customer' AND deleted_at = ''",
      ).getSingle();
      expect((persisted.data['balance'] as num).toDouble(), -36.25);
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

  test(
    'AUD-T01C-W06-CUS001-RESTART customer create survives a fresh AppStore restart',
    () async {
      await store.commerce.addOrUpdateCustomer(
        _customer('w06-restart-create', 'W06 Restart Customer'),
      );
      await store.runtime.prepareForShutdown();
      store.dispose();

      store = AppStore();
      await store.runtime.initialize();

      expect(await _customerRows("WHERE id = 'w06-restart-create' AND deleted_at = ''"), 1);
      final reopened = store.commerce.customers.singleWhere(
        (item) => item.id == 'w06-restart-create',
      );
      expect(reopened.name, 'W06 Restart Customer');
      expect(reopened.phone, '555-w06-restart-create');
    },
  );

  test(
    'AUD-T01C-W06-CUS002-SYNC customer edit persists normalized values and one update event',
    () async {
      await store.commerce.addOrUpdateCustomer(
        _customer('w06-edit-customer', 'W06 Before Edit'),
      );
      await store.commerce.addOrUpdateCustomer(
        Customer(
          id: 'w06-edit-customer',
          name: '  W06 After Edit  ',
          phone: '555-updated',
          address: 'W06 updated address',
        ),
      );

      final saved = await SqliteMigrationManager.database!.customSelect(
        'SELECT name, phone, address FROM customers WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>('w06-edit-customer')],
      ).getSingle();
      expect(saved.read<String>('name'), 'W06 After Edit');
      expect(saved.read<String>('phone'), '555-updated');
      expect(saved.read<String>('address'), 'W06 updated address');
      final updates = await SqliteMigrationManager.database!.customSelect(
        "SELECT operation FROM sync_events WHERE entity_type = 'customer' AND entity_id = ? AND operation = 'update'",
        variables: <Variable<Object>>[Variable<String>('w06-edit-customer')],
      ).get();
      expect(updates, hasLength(1));
    },
  );

  test(
    'AUD-T01C-W06-CUS002-PERMISSIONS view-only role cannot edit customer',
    () async {
      await store.commerce.addOrUpdateCustomer(
        _customer('w06-denied-edit', 'W06 Protected Customer'),
      );
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'w06-edit-reader',
          fullName: 'W06 edit reader',
          username: 'w06-edit-reader',
          passwordHash: '',
          roleId: 'w06-edit-reader-role',
          extraPermissions: <String>{AppPermission.customersView},
        ),
        currentRole: 'W06 customer view only',
        permissions: const <String>{AppPermission.customersView},
        rememberLogin: false,
      );

      await expectLater(
        store.commerce.addOrUpdateCustomer(
          Customer(
            id: 'w06-denied-edit',
            name: 'W06 Unauthorized Change',
            phone: '555-forbidden',
            address: 'Forbidden address',
          ),
        ),
        throwsStateError,
      );
      final saved = await SqliteMigrationManager.database!.customSelect(
        'SELECT name, phone, address FROM customers WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>('w06-denied-edit')],
      ).getSingle();
      expect(saved.read<String>('name'), 'W06 Protected Customer');
      expect(saved.read<String>('phone'), '555-w06-denied-edit');
      expect(
        store.commerce.customers.singleWhere((item) => item.id == 'w06-denied-edit').name,
        'W06 Protected Customer',
      );
    },
  );

  test(
    'AUD-T01C-W06-CUS002-CONCURRENCY concurrent edits persist one complete customer value set',
    () async {
      await store.commerce.addOrUpdateCustomer(
        _customer('w06-edit-race', 'W06 Before Race'),
      );
      await Future.wait<void>(<Future<void>>[
        store.commerce.addOrUpdateCustomer(
          Customer(
            id: 'w06-edit-race',
            name: 'W06 Race A',
            phone: '555-A',
            address: 'Address A',
          ),
        ),
        store.commerce.addOrUpdateCustomer(
          Customer(
            id: 'w06-edit-race',
            name: 'W06 Race B',
            phone: '555-B',
            address: 'Address B',
          ),
        ),
      ]);
      final saved = await SqliteMigrationManager.database!.customSelect(
        'SELECT name, phone, address FROM customers WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>('w06-edit-race')],
      ).getSingle();
      final actual = <String>{
        '${saved.read<String>('name')}|${saved.read<String>('phone')}|${saved.read<String>('address')}',
      };
      expect(actual, anyOf(<String>{'W06 Race A|555-A|Address A'}, <String>{'W06 Race B|555-B|Address B'}));
    },
  );

  test(
    'AUD-T01C-W06-CUS002-FAILURE_ATOMICITY failed customer update retains prior durable and cached values',
    () async {
      await store.commerce.addOrUpdateCustomer(
        _customer('w06-edit-abort', 'W06 Stable Customer'),
      );
      final database = SqliteMigrationManager.database!;
      await database.customStatement('''
        CREATE TRIGGER w06_abort_customer_update
        BEFORE UPDATE ON customers
        WHEN NEW.id = 'w06-edit-abort'
        BEGIN
          SELECT RAISE(ABORT, 'injected W06 customer update failure');
        END
      ''');
      try {
        await expectLater(
          store.commerce.addOrUpdateCustomer(
            Customer(
              id: 'w06-edit-abort',
              name: 'W06 Rejected Customer Edit',
              phone: '555-rejected',
              address: 'Rejected address',
            ),
          ),
          throwsA(anything),
        );
      } finally {
        await database.customStatement(
          'DROP TRIGGER IF EXISTS w06_abort_customer_update',
        );
      }
      final saved = await database.customSelect(
        'SELECT name, phone, address FROM customers WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>('w06-edit-abort')],
      ).getSingle();
      expect(saved.read<String>('name'), 'W06 Stable Customer');
      expect(saved.read<String>('phone'), '555-w06-edit-abort');
      expect(saved.read<String>('address'), 'W06 test address');
      final cached = store.commerce.customers.singleWhere(
        (item) => item.id == 'w06-edit-abort',
      );
      expect(cached.name, 'W06 Stable Customer');
    },
  );

  test(
    'AUD-T01C-W06-CUS002-RESTART edited customer fields survive a fresh AppStore restart',
    () async {
      await store.commerce.addOrUpdateCustomer(
        _customer('w06-restart-edit', 'W06 Before Restart Edit'),
      );
      await store.commerce.addOrUpdateCustomer(
        Customer(
          id: 'w06-restart-edit',
          name: 'W06 After Restart Edit',
          phone: '555-after-restart',
          address: 'Updated before restart',
        ),
      );
      await store.runtime.prepareForShutdown();
      store.dispose();
      store = AppStore();
      await store.runtime.initialize();

      final row = await SqliteMigrationManager.database!.customSelect(
        'SELECT name, phone, address FROM customers WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>('w06-restart-edit')],
      ).getSingle();
      expect(row.read<String>('name'), 'W06 After Restart Edit');
      expect(row.read<String>('phone'), '555-after-restart');
      expect(
        store.commerce.customers.singleWhere((item) => item.id == 'w06-restart-edit').address,
        'Updated before restart',
      );
    },
  );

  test(
    'AUD-T01C-W06-CUS003-CONCURRENCY simultaneous customer deletes leave one tombstone and delete event',
    () async {
      await store.commerce.addOrUpdateCustomer(
        _customer('w06-delete-race', 'W06 Delete Race'),
      );
      await Future.wait<void>(<Future<void>>[
        store.commerce.deleteCustomer('w06-delete-race'),
        store.commerce.deleteCustomer('w06-delete-race'),
      ]);
      expect(await _customerRows("WHERE id = 'w06-delete-race' AND deleted_at <> ''"), 1);
      final events = await SqliteMigrationManager.database!.customSelect(
        "SELECT operation FROM sync_events WHERE entity_type = 'customer' AND entity_id = ? AND operation = 'delete'",
        variables: <Variable<Object>>[Variable<String>('w06-delete-race')],
      ).get();
      expect(events, hasLength(1));
    },
  );

  test(
    'AUD-T01C-W06-CUS003-PERMISSIONS view-only role cannot delete customer',
    () async {
      await store.commerce.addOrUpdateCustomer(
        _customer('w06-denied-delete', 'W06 Denied Delete'),
      );
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'w06-delete-reader',
          fullName: 'W06 delete reader',
          username: 'w06-delete-reader',
          passwordHash: '',
          roleId: 'w06-delete-reader-role',
          extraPermissions: <String>{AppPermission.customersView},
        ),
        currentRole: 'W06 customer view only',
        permissions: const <String>{AppPermission.customersView},
        rememberLogin: false,
      );

      await expectLater(
        store.commerce.deleteCustomer('w06-denied-delete'),
        throwsStateError,
      );
      expect(await _customerRows("WHERE id = 'w06-denied-delete' AND deleted_at = ''"), 1);
      final deleteEvents = await SqliteMigrationManager.database!.customSelect(
        "SELECT operation FROM sync_events WHERE entity_type = 'customer' AND entity_id = 'w06-denied-delete' AND operation = 'delete'",
      ).get();
      expect(deleteEvents, isEmpty);
    },
  );

  test(
    'AUD-T01C-W06-CUS003-REVERSAL restoring a tombstoned customer reactivates same identity',
    () async {
      await store.commerce.addOrUpdateCustomer(
        _customer('w06-restore-customer', 'W06 Restore Customer'),
      );
      await store.commerce.deleteCustomer('w06-restore-customer');
      expect(await _customerRows("WHERE id = 'w06-restore-customer' AND deleted_at <> ''"), 1);

      await store.commerce.addOrUpdateCustomer(
        Customer(
          id: 'w06-restore-customer',
          name: 'W06 Restored Customer',
          phone: '555-restored',
          address: 'Restored address',
        ),
      );

      expect(await _customerRows("WHERE id = 'w06-restore-customer' AND deleted_at = ''"), 1);
      expect(await _customerRows("WHERE id = 'w06-restore-customer'"), 1);
      expect(
        store.commerce.customers.singleWhere((item) => item.id == 'w06-restore-customer').name,
        'W06 Restored Customer',
      );
    },
  );

  test(
    'AUD-T01C-W06-CUS003-FAILURE_ATOMICITY aborted customer tombstone preserves live row and event history',
    () async {
      await store.commerce.addOrUpdateCustomer(
        _customer('w06-delete-abort', 'W06 Delete Abort'),
      );
      final database = SqliteMigrationManager.database!;
      await database.customStatement('''
        CREATE TRIGGER w06_abort_customer_delete
        BEFORE UPDATE ON customers
        WHEN NEW.id = 'w06-delete-abort' AND NEW.deleted_at <> OLD.deleted_at
        BEGIN
          SELECT RAISE(ABORT, 'injected W06 customer delete failure');
        END
      ''');
      try {
        await expectLater(
          store.commerce.deleteCustomer('w06-delete-abort'),
          throwsA(anything),
        );
      } finally {
        await database.customStatement(
          'DROP TRIGGER IF EXISTS w06_abort_customer_delete',
        );
      }
      expect(await _customerRows("WHERE id = 'w06-delete-abort' AND deleted_at = ''"), 1);
      expect(await _customerRows("WHERE id = 'w06-delete-abort' AND deleted_at <> ''"), 0);
      expect(
        store.commerce.customers.singleWhere((item) => item.id == 'w06-delete-abort').deletedAt,
        isNull,
      );
      final deleteEvents = await database.customSelect(
        "SELECT operation FROM sync_events WHERE entity_type = 'customer' AND entity_id = 'w06-delete-abort' AND operation = 'delete'",
      ).get();
      expect(deleteEvents, isEmpty);
    },
  );
}
