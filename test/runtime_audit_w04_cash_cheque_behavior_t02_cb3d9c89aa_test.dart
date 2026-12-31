// T02 targeted integration: 361ab09a2f8698739f930497af8b848bf403aef7
// Original witness: test/runtime_audit_w04_cash_cheque_behavior_test.dart
// Only the ledger-routed test registrations are retained; runtime NOT_RUN.
import 'dart:io';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'support/test_business_session_context.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/services/cash_operation_service.dart';
import 'package:ventio/core/services/cash_ledger_service.dart';
import 'package:ventio/core/services/cash_phase7_migration_service.dart';
import 'package:ventio/core/services/cash_reversal_service.dart';
import 'package:ventio/core/services/cash_receipt_pdf_service.dart';
import 'package:ventio/core/services/cash_shift_report_pdf_service.dart';
import 'package:ventio/models/cash_ledger_transaction.dart';
import 'package:ventio/models/store_profile.dart';
import 'phase5_manufacturing_transfer_test.dart' as phase5Support;
import 'package:ventio/core/services/payment_voucher_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';
import 'package:ventio/models/user_role.dart';

const _now = '2026-08-19T12:00:00.000Z';

Future<VentioDriftDatabase> _db() async {
  final db = VentioDriftDatabase(NativeDatabase.memory());
  await db.initializeFoundation();
  SqliteMigrationManager.useDatabaseForTesting(db);
  return db;
}

Future<void> _seedDrawer(VentioDriftDatabase db, {double balance = 100}) async {
  await db.customInsert('''
    INSERT INTO cash_locations
      (id, code, name, type, account_id, current_balance, created_at, updated_at,
       store_id, branch_id, device_id)
    VALUES ('w04-drawer', 'W04-DRAW', 'W04 drawer', 'cash_drawer', 'acc_cash',
            ?, ?, ?, 'store-1', 'main', 'dev-1')
    ''', variables: <Variable<Object>>[
    Variable<double>(balance),
    const Variable<String>(_now),
    const Variable<String>(_now),
  ]);
  await db.customInsert('''
    INSERT INTO cash_drawer_sessions
      (id, drawer_no, cash_location_id, opened_at, status, opening_balance,
       expected_cash, store_id, branch_id)
    VALUES ('w04-shift', 'W04-SHIFT', 'w04-drawer', ?, 'open', ?, ?, 'store-1', 'main')
    ''', variables: <Variable<Object>>[
    const Variable<String>(_now),
    Variable<double>(balance),
    Variable<double>(balance),
  ]);
}

Future<double> _balance(VentioDriftDatabase db) async =>
    (await db.customSelect("SELECT current_balance FROM cash_locations WHERE id='w04-drawer'")
            .getSingle())
        .read<double>('current_balance');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  group('W04 cash and cheque behavioral closure', () {









































    test('cash withdrawal reversal restores cash and preserves original rows',
        () async {
      final db = await _db();
      addTearDown(() async {
        await db.close();
        SqliteMigrationManager.resetForTesting();
      });
      await _seedDrawer(db);
      final operation = await CashOperationService(
        db,
        authorization: TestBusinessSessionContext(),
      ).withdrawal(
        cashLocationId: 'w04-drawer',
        cashDrawerSessionId: 'w04-shift',
        counterpartAccountId: 'acc_owner_capital',
        amount: 25,
        idempotencyKey: 'w04-withdraw-reversal',
      );
      expect(await _balance(db), 75);

      expect(
        await CashReversalService(db).reverseReference(
          referenceType: 'cash_withdrawal',
          referenceId: operation.id,
          reason: 'W04 withdrawal correction',
          createdBy: 'W04 operator',
          createdByUserId: 'w04-user',
        ),
        1,
      );
      expect(await _balance(db), 100);
      final rows = await db.customSelect(
        'SELECT type, direction, reversal_of_id FROM cash_ledger_transactions '
        'WHERE reference_id = ? OR reversal_of_id <> ? ORDER BY created_at',
        variables: <Variable<Object>>[
          Variable<String>(operation.id),
          Variable<String>(''),
        ],
      ).get();
      expect(rows, hasLength(2));
      expect(rows.first.read<String>('type'), 'cash_withdrawal');
      expect(rows.first.read<String>('direction'), 'out');
      expect(rows.last.read<String>('type'), 'reversal');
      expect(rows.last.read<String>('direction'), 'in');
      expect(rows.last.read<String>('reversal_of_id'), isNotEmpty);
      final original = await db.customSelect(
        'SELECT status FROM cash_operations WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(operation.id)],
      ).getSingle();
      expect(original.read<String>('status'), 'reversed');
    });

    test('concurrent cash withdrawals cannot spend the same drawer balance',
        () async {
      final db = await _db();
      addTearDown(() async {
        await db.close();
        SqliteMigrationManager.resetForTesting();
      });
      await _seedDrawer(db);
      final service = CashOperationService(
        db,
        authorization: TestBusinessSessionContext(),
      );
      Future<Object> withdraw(String key) async {
        try {
          return await service.withdrawal(
            cashLocationId: 'w04-drawer',
            cashDrawerSessionId: 'w04-shift',
            counterpartAccountId: 'acc_owner_capital',
            amount: 60,
            idempotencyKey: key,
          );
        } catch (error) {
          return error;
        }
      }

      final results = await Future.wait<Object>(<Future<Object>>[
        withdraw('w04-withdraw-race-a'),
        withdraw('w04-withdraw-race-b'),
      ]);
      expect(results.whereType<CashOperationResult>(), hasLength(1));
      expect(await _balance(db), 40);
      final operations = await db.customSelect(
        "SELECT COUNT(*) AS n FROM cash_operations WHERE operation_type = 'cash_withdrawal'",
      ).getSingle();
      expect(operations.read<int>('n'), 1);
    });

    test('cash withdrawal ledger failure rolls back every posting row',
        () async {
      final db = await _db();
      addTearDown(() async {
        await db.close();
        SqliteMigrationManager.resetForTesting();
      });
      await _seedDrawer(db);
      await db.customStatement('''
        CREATE TEMP TRIGGER w04_reject_withdrawal_ledger
        BEFORE INSERT ON cash_ledger_transactions
        WHEN NEW.type = 'cash_withdrawal'
        BEGIN SELECT RAISE(ABORT, 'W04 injected withdrawal ledger failure'); END
      ''');
      await expectLater(
        CashOperationService(
          db,
          authorization: TestBusinessSessionContext(),
        ).withdrawal(
          cashLocationId: 'w04-drawer',
          cashDrawerSessionId: 'w04-shift',
          counterpartAccountId: 'acc_owner_capital',
          amount: 25,
          idempotencyKey: 'w04-withdraw-atomic',
        ),
        throwsA(anything),
      );
      expect(await _balance(db), 100);
      for (final query in <String>[
        "SELECT COUNT(*) AS n FROM cash_operations WHERE idempotency_key = 'w04-withdraw-atomic'",
        "SELECT COUNT(*) AS n FROM cash_ledger_transactions WHERE type = 'cash_withdrawal' AND idempotency_key = 'w04-withdraw-atomic:ledger'",
        "SELECT COUNT(*) AS n FROM journal_entries WHERE reference_type = 'cash_withdrawal' AND reference_id IN (SELECT id FROM cash_operations WHERE idempotency_key = 'w04-withdraw-atomic')",
      ]) {
        expect((await db.customSelect(query).getSingle()).read<int>('n'), 0);
      }
      await db.customStatement('DROP TRIGGER w04_reject_withdrawal_ledger');
    });
  });
}
