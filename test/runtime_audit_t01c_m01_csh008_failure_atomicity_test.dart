import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/cash_ledger_service.dart';
import 'package:ventio/core/services/payment_voucher_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';

const _createdAt = '2026-08-19T12:00:00.000Z';

void main() {
  late VentioDriftDatabase database;

  setUp(() async {
    database = VentioDriftDatabase(NativeDatabase.memory());
    await database.initializeFoundation();
    SqliteMigrationManager.useDatabaseForTesting(database);
  });

  tearDown(() async {
    await SqliteMigrationManager.resetForTesting();
    await database.close();
  });

  test(
    'AUD-T01C-M01-CSH008-FAILURE_ATOMICITY later legacy insert failure rolls back earlier cash-history backfill',
    () async {
      await database.customInsert('''
        INSERT INTO cash_locations
          (id, code, name, type, account_id, is_default, is_active,
           current_balance, created_at, updated_at, store_id, branch_id, device_id)
        VALUES ('t01c-csh008-drawer', 'T01C-CSH008-DRAWER', 'T01C cash history drawer',
                'cash_drawer', 'acc_cash', 1, 1, 123.45, ?, ?, 'store-1', 'main', 'dev-1')
      ''', variables: const <Variable<Object>>[
        Variable<String>(_createdAt),
        Variable<String>(_createdAt),
      ]);
      await database.customInsert('''
        INSERT INTO receipt_vouchers
          (id, voucher_no, customer_id, customer_name, voucher_date, amount,
           unallocated_amount, payment_method, cash_location_id, status,
           created_at, updated_at, store_id, branch_id)
        VALUES ('t01c-csh008-voucher', 'T01C-RC-008', 't01c-customer', 'T01C customer',
                ?, 17.25, 17.25, 'Cash', 't01c-csh008-drawer', 'posted', ?, ?, 'store-1', 'main')
      ''', variables: const <Variable<Object>>[
        Variable<String>(_createdAt),
        Variable<String>(_createdAt),
        Variable<String>(_createdAt),
      ]);
      await database.customInsert('''
        INSERT INTO account_transactions
          (id, entity_type, created_at, updated_at, deleted_at, device_id,
           sync_status, store_id, branch_id, version, last_modified_by_device_id,
           sort_index, account_type, account_id, account_name, transaction_date,
           transaction_type, reference_id, reference_no, debit, credit, currency,
           payment_method, note)
        VALUES ('t01c-csh008-late-failure', 'account_transaction', ?, ?, '', 'dev-1',
                'synced', 'store-1', 'main', 1, 'dev-1', 1, 'customer',
                't01c-customer', 'T01C customer', ?, 'paymentReceived', '',
                'T01C-RC-LATE', 0, 8.50, 'USD', 'Cash', 'later backfill row')
      ''', variables: const <Variable<Object>>[
        Variable<String>(_createdAt),
        Variable<String>(_createdAt),
        Variable<String>(_createdAt),
      ]);

      await database.customStatement('''
        CREATE TRIGGER t01c_reject_late_cash_history_insert
        BEFORE INSERT ON cash_ledger_transactions
        WHEN NEW.reference_id = 't01c-csh008-late-failure'
        BEGIN
          SELECT RAISE(ABORT, 'T01C injected later cash-history insert failure');
        END;
      ''');

      await expectLater(
        PaymentVoucherService(database).backfillLegacyCashLedger(),
        throwsA(isA<Exception>()),
      );

      final priorVoucherLedger = await database.customSelect(
        "SELECT COUNT(*) AS n FROM cash_ledger_transactions "
        "WHERE reference_type = 'receipt_voucher' "
        "AND reference_id = 't01c-csh008-voucher' AND deleted_at = ''",
      ).getSingle();
      final laterLegacyLedger = await database.customSelect(
        "SELECT COUNT(*) AS n FROM cash_ledger_transactions "
        "WHERE reference_type = 'legacy_account_transaction' "
        "AND reference_id = 't01c-csh008-late-failure' AND deleted_at = ''",
      ).getSingle();
      final sourceMovement = await database.customSelect(
        "SELECT credit, sync_status, version FROM account_transactions "
        "WHERE id = 't01c-csh008-late-failure'",
      ).getSingle();
      final drawerBalance = await database.customSelect(
        "SELECT current_balance FROM cash_locations WHERE id = 't01c-csh008-drawer'",
      ).getSingle();

      expect((priorVoucherLedger.data['n'] as num).toInt(), 0);
      expect((laterLegacyLedger.data['n'] as num).toInt(), 0);
      expect((sourceMovement.data['credit'] as num).toDouble(), 8.50);
      expect(sourceMovement.data['sync_status'], 'synced');
      expect((sourceMovement.data['version'] as num).toInt(), 1);
      expect((drawerBalance.data['current_balance'] as num).toDouble(), 123.45);
      expect(await CashLedgerService(database).list(search: 'T01C-RC-008'), isEmpty);
    },
  );
}
