import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';
import 'package:ventio/models/journal_entry.dart';

void main() {
  late VentioDriftDatabase database;

  setUp(() async {
    database = VentioDriftDatabase(NativeDatabase.memory());
    await database.initializeFoundation();
    SqliteMigrationManager.useDatabaseForTesting(database);
  });

  tearDown(SqliteMigrationManager.resetForTesting);

  test(
    'changing the sales-tax role does not hide tax already posted to its former account',
    () async {
      addTearDown(database.close);
      final oldSalesTaxAccount =
          await AccountingService.resolveAccountRole('sales_tax');
      final newSalesTaxAccount = await AccountingService.createAccount(
        code: '9972',
        name: 'R26 new sales tax role fixture',
        type: 'liability',
        normalBalance: 'credit',
        subtype: 'tax_payable',
      );
      final entryDate = DateTime.utc(2038, 7, 15, 11);
      await AccountingService.createPostedEntry(
        JournalEntryDraft(
          entryDate: entryDate,
          referenceType: 'audit_r26_tax_role',
          referenceId: 'r26-historical-sales-tax',
          description: 'R26 historical tax-role fixture',
          lines: <JournalLineDraft>[
            const JournalLineDraft(
              accountId: 'acc_cash',
              debit: 25,
              credit: 0,
            ),
            JournalLineDraft(
              accountId: oldSalesTaxAccount,
              debit: 0,
              credit: 25,
            ),
          ],
        ),
      );
      final from = entryDate.subtract(const Duration(days: 1));
      final to = entryDate.add(const Duration(days: 1));
      final before = await AccountingService.taxReport(from: from, to: to);
      expect(before.outputTax, 25);

      Object? roleUpdateError;
      try {
        await AccountingService.updateAccountRole(
          roleKey: 'sales_tax',
          accountId: newSalesTaxAccount.id,
        );
      } catch (error) {
        roleUpdateError = error;
      }

      if (roleUpdateError != null) {
        expect(
          roleUpdateError,
          anyOf(isA<StateError>(), isA<ArgumentError>()),
        );
        expect(
          await AccountingService.resolveAccountRole('sales_tax'),
          oldSalesTaxAccount,
        );
      }
      final after = await AccountingService.taxReport(from: from, to: to);
      expect(
        after.outputTax,
        25,
        reason: 'A role change must not remove posted tax from its original period.',
      );
      final historical = await database.customSelect(
        '''
        SELECT jl.account_id, jl.credit
        FROM journal_entries je
        INNER JOIN journal_lines jl ON jl.entry_id = je.id
        WHERE je.reference_type = 'audit_r26_tax_role'
          AND je.reference_id = 'r26-historical-sales-tax'
          AND je.status = 'posted' AND je.deleted_at = ''
        ''',
      ).get();
      expect(historical, hasLength(2));
      expect(
        historical.any(
          (row) =>
              row.data['account_id'] == oldSalesTaxAccount &&
              (row.data['credit'] as num).toDouble() == 25,
        ),
        isTrue,
      );
    },
  );
}
