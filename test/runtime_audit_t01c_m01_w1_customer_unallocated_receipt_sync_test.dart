import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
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
    const grants = <String>{AppPermission.customersPaymentManage};
    await store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'm01-w1-customer-unallocated-receipt-actor',
        fullName: 'M01 W1 Receipt Actor',
        username: 'm01-w1-receipt-actor',
        roleId: 'm01-w1-receipt-role',
        passwordHash: '',
        extraPermissions: grants,
      ),
      currentRole: 'M01 W1 customer receipt fixture',
      permissions: grants,
      rememberLogin: false,
    );
  });

  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'unallocated customer receipt persists its amount and pending sync state',
    () async {
      const customerId = 'm01-w1-unallocated-receipt-customer';
      const idempotencyKey = 'm01-w1-unallocated-receipt-key';
      await store.commerce.addOrUpdateCustomer(
        const Customer(
          id: customerId,
          name: 'M01 W1 Unallocated Receipt Customer',
          phone: '555-4100',
          address: '41 W1 Receipt Road',
        ),
      );

      await store.accounting.settleAccountPayment(
        accountType: 'customer',
        accountId: customerId,
        accountName: 'M01 W1 Unallocated Receipt Customer',
        amount: 37.50,
        paymentMethod: 'Card',
        idempotencyKey: idempotencyKey,
      );

      final rows = await SqliteMigrationManager.database!.customSelect(
        'SELECT customer_id, amount, unallocated_amount, sync_status '
        'FROM receipt_vouchers WHERE idempotency_key = ?',
        variables: <Variable<Object>>[Variable<String>(idempotencyKey)],
      ).get();
      expect(rows, hasLength(1));
      expect(rows.single.read<String>('customer_id'), customerId);
      expect(rows.single.read<double>('amount'), 37.50);
      expect(rows.single.read<double>('unallocated_amount'), 37.50);
      expect(rows.single.read<String>('sync_status'), 'pending');

      final receivedState = await SqliteMigrationManager.database!.customSelect(
        'SELECT r.id AS receipt_id, a.id AS account_transaction_id, '
        'a.account_type, a.account_id, a.transaction_type, a.reference_id, '
        'a.debit, a.credit, a.sync_status '
        'FROM receipt_vouchers r JOIN account_transactions a '
        'ON a.reference_id = r.id '
        "AND a.account_type = 'customer' "
        "AND a.transaction_type = 'paymentReceived' "
        'WHERE r.idempotency_key = ?',
        variables: <Variable<Object>>[Variable<String>(idempotencyKey)],
      ).get();
      expect(receivedState, hasLength(1));
      expect(receivedState.single.read<String>('receipt_id'), isNotEmpty);
      expect(receivedState.single.read<String>('account_transaction_id'),
          contains('customer-account-payment'));
      expect(receivedState.single.read<String>('account_type'), 'customer');
      expect(receivedState.single.read<String>('account_id'), customerId);
      expect(receivedState.single.read<String>('transaction_type'),
          'paymentReceived');
      expect(receivedState.single.read<String>('reference_id'),
          receivedState.single.read<String>('receipt_id'));
      expect(receivedState.single.read<double>('debit'), 0);
      expect(receivedState.single.read<double>('credit'), 37.50);
      expect(receivedState.single.read<String>('sync_status'), 'pending');
    },
  );
}
