import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/supplier.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  // AUD-T01C-M01-W3-SUP004-PERMISSIONS
  test('supplier payment requires suppliersPaymentManage before persistence',
      () async {
    final store = await support.readyPhase5SqliteStore();
    const supplierId = 'm01-w3-sup004-permission-supplier';
    const paymentKey = 'm01-w3-sup004-permission-payment';
    const actor = AppUser(
      id: 'm01-w3-sup004-viewer',
      fullName: 'M01 W3 supplier payment viewer',
      username: 'm01-w3-sup004-viewer',
      passwordHash: '',
      roleId: 'm01-w3-sup004-viewer-role',
    );
    await store.commerce.addOrUpdateSupplier(
      const Supplier(
        id: supplierId,
        name: 'M01 W3 supplier permission fixture',
        phone: '',
        address: '',
        notes: '',
      ),
    );

    Future<void> pay() => store.accounting.settleAccountPayment(
          accountType: 'supplier',
          accountId: supplierId,
          accountName: 'M01 W3 supplier permission fixture',
          amount: 9.25,
          paymentMethod: 'Bank transfer',
          date: DateTime.utc(2030, 4, 20),
          idempotencyKey: paymentKey,
        );

    await store.security.applySessionUser(
      activeUser: actor,
      currentRole: 'M01 W3 supplier payment viewer',
      permissions: const <String>{AppPermission.accountingView},
      rememberLogin: false,
    );
    await expectLater(
      pay(),
      throwsA(
        predicate<Object>(
          (error) => error.toString().contains(
            AppPermission.suppliersPaymentManage,
          ),
        ),
      ),
    );
    final db = SqliteMigrationManager.database!;
    var rows = await db.customSelect(
      'SELECT COUNT(*) AS n FROM payment_vouchers WHERE idempotency_key = ?',
      variables: const <Variable<Object>>[Variable<String>(paymentKey)],
    ).getSingle();
    expect(rows.read<int>('n'), 0);

    await store.security.applySessionUser(
      activeUser: actor,
      currentRole: 'M01 W3 supplier payment manager',
      permissions: const <String>{AppPermission.suppliersPaymentManage},
      rememberLogin: false,
    );
    await pay();
    rows = await db.customSelect(
      'SELECT COUNT(*) AS n FROM payment_vouchers WHERE idempotency_key = ?',
      variables: const <Variable<Object>>[Variable<String>(paymentKey)],
    ).getSingle();
    expect(rows.read<int>('n'), 1);
  });
}
