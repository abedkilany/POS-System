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
        id: 'm01-w1-unallocated-boundary-actor',
        fullName: 'M01 W1 Unallocated Boundary Actor',
        username: 'm01-w1-unallocated-boundary-actor',
        roleId: 'm01-w1-unallocated-boundary-role',
        passwordHash: '',
        extraPermissions: grants,
      ),
      currentRole: 'M01 W1 unallocated receipt boundary actor',
      permissions: grants,
      rememberLogin: false,
    );
  });

  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'zero customer account receipt is rejected without durable effects',
    () async {
      const customerId = 'm01-w1-unallocated-boundary-customer';
      await store.commerce.addOrUpdateCustomer(
        const Customer(
          id: customerId,
          name: 'M01 W1 Unallocated Boundary Customer',
          phone: '',
          address: '',
        ),
      );

      await expectLater(
        store.accounting.settleAccountPayment(
          accountType: 'customer',
          accountId: customerId,
          accountName: 'M01 W1 Unallocated Boundary Customer',
          amount: 0,
          paymentMethod: 'Card',
          idempotencyKey: 'm01-w1-unallocated-boundary-key',
        ),
        throwsArgumentError,
      );

      final db = SqliteMigrationManager.database!;
      final vouchers = await db.customSelect(
        'SELECT COUNT(*) AS row_count FROM receipt_vouchers '
        'WHERE idempotency_key = ?',
        variables: <Variable<Object>>[
          const Variable<String>('m01-w1-unallocated-boundary-key'),
        ],
      ).getSingle();
      final customerTransactions = await db.customSelect(
        'SELECT COUNT(*) AS row_count FROM account_transactions '
        "WHERE account_type = 'customer' AND account_id = ?",
        variables: <Variable<Object>>[Variable<String>(customerId)],
      ).getSingle();
      expect(vouchers.read<int>('row_count'), 0);
      expect(customerTransactions.read<int>('row_count'), 0);
    },
  );
}
