import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/customer.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  late AppStore store;

  setUp(() async {
    store = await support.readyPhase5SqliteStore();
  });

  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'unallocated customer receipt and ledger credit survive SQLite reopen',
    () async {
      const customerId = 'm01-w1-unallocated-restart-customer';
      const idempotencyKey = 'm01-w1-unallocated-restart-key';
      await store.commerce.addOrUpdateCustomer(
        const Customer(
          id: customerId,
          name: 'M01 W1 Unallocated Restart Customer',
          phone: '',
          address: '',
        ),
      );
      const grants = <String>{AppPermission.customersPaymentManage};
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm01-w1-unallocated-restart-actor',
          fullName: 'M01 W1 Unallocated Restart Actor',
          username: 'm01-w1-unallocated-restart-actor',
          roleId: 'm01-w1-unallocated-restart-role',
          passwordHash: '',
          extraPermissions: grants,
        ),
        currentRole: 'M01 W1 unallocated restart actor',
        permissions: grants,
        rememberLogin: false,
      );
      await store.accounting.settleAccountPayment(
        accountType: 'customer',
        accountId: customerId,
        accountName: 'M01 W1 Unallocated Restart Customer',
        amount: 37.50,
        paymentMethod: 'Card',
        idempotencyKey: idempotencyKey,
      );

      final initial = await SqliteMigrationManager.database!.customSelect(
        'SELECT id, customer_id, amount, unallocated_amount '
        'FROM receipt_vouchers WHERE idempotency_key = ?',
        variables: <Variable<Object>>[Variable<String>(idempotencyKey)],
      ).getSingle();
      final receiptId = initial.read<String>('id');
      expect(initial.read<String>('customer_id'), customerId);
      expect(initial.read<double>('amount'), 37.50);
      expect(initial.read<double>('unallocated_amount'), 37.50);

      await support.shutdownPhase5SqliteStoreForTesting();
      final foundation =
          await SqliteMigrationManager.initializeFromExistingSqliteIfValidated();
      expect(foundation.sqliteFoundationReady, isTrue);
      final reopenedDatabase = SqliteMigrationManager.database!;
      await LocalDatabaseService.useSqliteDatabaseForTesting(reopenedDatabase);
      await LocalDatabaseService.initialize();
      final reopened = AppStore();
      addTearDown(() async {
        await reopened.runtime.prepareForShutdown();
        reopened.dispose();
      });
      await reopened.runtime.initialize();
      expect(await reopened.security.login('owner', 'OwnerPass123'), isTrue);
      await reopened.runtime.ensureHeavyDataLoaded(failOnError: true);

      final persistedReceipt = await reopenedDatabase.customSelect(
        'SELECT id, customer_id, amount, unallocated_amount, status '
        'FROM receipt_vouchers WHERE idempotency_key = ?',
        variables: <Variable<Object>>[Variable<String>(idempotencyKey)],
      ).getSingle();
      final persistedLedger = await reopenedDatabase.customSelect(
        'SELECT account_type, account_id, transaction_type, reference_id, '
        'debit, credit FROM account_transactions WHERE reference_id = ? '
        'AND account_type = ?',
        variables: <Variable<Object>>[
          Variable<String>(receiptId),
          const Variable<String>('customer'),
        ],
      ).getSingle();
      expect(persistedReceipt.read<String>('id'), receiptId);
      expect(persistedReceipt.read<String>('customer_id'), customerId);
      expect(persistedReceipt.read<double>('amount'), 37.50);
      expect(persistedReceipt.read<double>('unallocated_amount'), 37.50);
      expect(persistedReceipt.read<String>('status'), 'posted');
      expect(persistedLedger.read<String>('account_id'), customerId);
      expect(persistedLedger.read<String>('transaction_type'), 'paymentReceived');
      expect(persistedLedger.read<String>('reference_id'), receiptId);
      expect(persistedLedger.read<double>('debit'), 0);
      expect(persistedLedger.read<double>('credit'), 37.50);
    },
  );
}
