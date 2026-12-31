import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';

import 'support/test_business_session_context.dart';

void main() {
  test(
    'cash monitoring reconciles two funded locations after movements in both directions',
    () async {
      final database = VentioDriftDatabase(NativeDatabase.memory());
      addTearDown(SqliteMigrationManager.resetForTesting);
      await database.initializeFoundation();
      SqliteMigrationManager.useDatabaseForTesting(database);

      Future<String> createLocation(String code, String name, String type) async {
        await AccountingService.createCashLocation(
          name: name,
          type: type,
          code: code,
        );
        final row = await database.customSelect(
          "SELECT id FROM cash_locations WHERE code = ? AND deleted_at = ''",
          variables: [Variable<String>(code)],
        ).getSingle();
        return row.read<String>('id');
      }

      final vaultId = await createLocation('M01-MONITOR-A', 'M01 vault', 'main_vault');
      final bankId = await createLocation('M01-MONITOR-B', 'M01 bank', 'bank');
      await AccountingService.recordOpeningCashLocationBalance(
        cashLocationId: vaultId,
        amount: 100,
      );
      await AccountingService.recordOpeningCashLocationBalance(
        cashLocationId: bankId,
        amount: 20,
      );

      final authorization = TestBusinessSessionContext();
      final firstId = await AccountingService.createCashTransfer(
        authorization: authorization,
        fromLocationId: vaultId,
        toLocationId: bankId,
        amount: 25,
        idempotencyKey: 'm01-monitor-out',
      );
      final secondId = await AccountingService.createCashTransfer(
        authorization: authorization,
        fromLocationId: bankId,
        toLocationId: vaultId,
        amount: 12.50,
        idempotencyKey: 'm01-monitor-in',
      );
      expect(secondId, isNot(firstId));

      final balances = await AccountingService.listCashBalancesReport();
      final vault = balances.singleWhere((row) => row.id == vaultId);
      final bank = balances.singleWhere((row) => row.id == bankId);
      expect(vault.name, 'M01 vault');
      expect(vault.type, 'main_vault');
      expect(vault.balance, 87.50);
      expect(bank.name, 'M01 bank');
      expect(bank.type, 'bank');
      expect(bank.balance, 32.50);
      expect(vault.balance + bank.balance, 120);

      final transfers = await AccountingService.listCashTransferAuditReport();
      final out = transfers.singleWhere((row) => row.id == firstId);
      final back = transfers.singleWhere((row) => row.id == secondId);
      expect([out.accountCode, out.accountName, out.balance, out.status], [
        'M01 vault', 'M01 bank', 25, 'posted',
      ]);
      expect([back.accountCode, back.accountName, back.balance, back.status], [
        'M01 bank', 'M01 vault', 12.50, 'posted',
      ]);
      expect(out.referenceId, isNotEmpty);
      expect(back.referenceId, isNot(out.referenceId));
      final journals = await database.customSelect(
        "SELECT id, status FROM journal_entries "
        "WHERE id IN (?, ?) AND deleted_at = ''",
        variables: [
          Variable<String>(out.referenceId),
          Variable<String>(back.referenceId),
        ],
      ).get();
      expect(journals, hasLength(2));
      expect(journals.map((row) => row.data['status']), everyElement('posted'));
    },
  );
}
