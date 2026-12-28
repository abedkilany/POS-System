import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';

void main() {
  late VentioDriftDatabase db;

  setUp(() async {
    db = VentioDriftDatabase(NativeDatabase.memory());
    await db.initializeFoundation();
    SqliteMigrationManager.useDatabaseForTesting(db);
  });

  tearDown(() async {
    await db.close();
    await SqliteMigrationManager.resetForTesting();
  });

  test('replaying payment account creation writes one account and one audit',
      () async {
    Future<void> create() => AccountingService.createPaymentAccount(
          name: 'R12 settlement bank',
          type: 'bank',
          accountId: 'acc_cash',
          isDefault: true,
          notes: 'R12 retry',
          storeId: 'r12-store',
          branchId: 'r12-branch',
        );

    await Future.wait<void>(<Future<void>>[create(), create()]);

    final rows = await db.customSelect(
      "SELECT id FROM payment_accounts WHERE name = 'R12 settlement bank' AND type = 'bank' AND account_id = 'acc_cash' AND is_default = 1 AND notes = 'R12 retry' AND store_id = 'r12-store' AND branch_id = 'r12-branch' AND deleted_at = ''",
    ).get();
    expect(rows, hasLength(1));

    final auditCount = await db.customSelect(
      "SELECT COUNT(*) AS count FROM accounting_audit_log WHERE entity_type = 'payment_account' AND entity_id = ? AND action = 'create_payment_account'",
      variables: <Variable<Object>>[
        Variable<String>(rows.single.read<String>('id')),
      ],
    ).getSingle();
    expect(auditCount.read<int>('count'), 1);
  });
}
