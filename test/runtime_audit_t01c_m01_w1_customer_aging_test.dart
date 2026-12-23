import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_aging_service.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';

Future<VentioDriftDatabase> _openW1AgingDatabase() async {
  final db = VentioDriftDatabase(NativeDatabase.memory());
  await db.initializeFoundation();
  SqliteMigrationManager.useDatabaseForTesting(db);
  return db;
}

Future<String> _postW1AgingEntry({
  required String referenceId,
  required DateTime date,
  required List<JournalLineDraft> lines,
}) {
  return AccountingService.createPostedEntry(
    JournalEntryDraft(
      entryDate: date,
      referenceType: 'w1_customer_aging_fixture',
      referenceId: referenceId,
      referenceNo: referenceId,
      description: 'W1 aging fixture $referenceId',
      lines: lines,
    ),
  );
}

void main() {
  test(
    'customer aging allocates a later receipt FIFO across dated invoices',
    () async {
      final db = await _openW1AgingDatabase();
      addTearDown(SqliteMigrationManager.resetForTesting);
      addTearDown(db.close);

      final receivable = await AccountingService.createAccount(
        code: 'W19001',
        name: 'W1 customer aging receivable',
        type: 'asset',
        normalBalance: 'debit',
      );
      final revenue = await AccountingService.createAccount(
        code: 'W19002',
        name: 'W1 customer aging revenue',
        type: 'revenue',
        normalBalance: 'credit',
      );
      await AccountingService.updateDefaultAccount(
        key: 'default_customers_account_id',
        accountId: receivable.id,
      );

      await _postW1AgingEntry(
        referenceId: 'w1-old-invoice',
        date: DateTime.utc(2026, 3, 1),
        lines: <JournalLineDraft>[
          JournalLineDraft(
            accountId: receivable.id,
            debit: 100,
            credit: 0,
            partyType: 'customer',
            partyId: 'w1-customer',
            partyName: 'W1 Customer',
          ),
          JournalLineDraft(accountId: revenue.id, debit: 0, credit: 100),
        ],
      );
      await _postW1AgingEntry(
        referenceId: 'w1-new-invoice',
        date: DateTime.utc(2026, 3, 25),
        lines: <JournalLineDraft>[
          JournalLineDraft(
            accountId: receivable.id,
            debit: 60,
            credit: 0,
            partyType: 'customer',
            partyId: 'w1-customer',
            partyName: 'W1 Customer',
          ),
          JournalLineDraft(accountId: revenue.id, debit: 0, credit: 60),
        ],
      );
      await _postW1AgingEntry(
        referenceId: 'w1-receipt-120',
        date: DateTime.utc(2026, 4, 1),
        lines: <JournalLineDraft>[
          JournalLineDraft(
            accountId: receivable.id,
            debit: 0,
            credit: 120,
            partyType: 'customer',
            partyId: 'w1-customer',
            partyName: 'W1 Customer',
          ),
          const JournalLineDraft(accountId: 'acc_cash', debit: 120, credit: 0),
        ],
      );

      final report = await AccountingAgingService.customerAgingReport(
        asOfDate: DateTime.utc(2026, 4, 10),
      );
      expect(report.total, 40);
      expect(report.rows, hasLength(1));
      expect(report.rows.single.partyId, 'w1-customer');
      expect(report.rows.single.partyName, 'W1 Customer');
      expect(report.rows.single.current, 0);
      expect(report.rows.single.days1To30, 40);
      expect(report.rows.single.days31To60, 0);
      expect(report.openDocuments, hasLength(1));
      expect(report.openDocuments.single.number, 'w1-new-invoice');
      expect(report.openDocuments.single.originalAmount, 60);
      expect(report.openDocuments.single.openAmount, 40);

      final persisted = await db.customSelect(
        '''
        SELECT je.reference_id, je.status, jl.debit, jl.credit, jl.party_id
        FROM journal_entries je
        JOIN journal_lines jl ON jl.entry_id = je.id
        WHERE jl.account_id = ? AND jl.party_type = 'customer'
          AND jl.party_id = 'w1-customer'
        ORDER BY je.entry_date, je.reference_id
        ''',
        variables: <Variable<Object>>[Variable<String>(receivable.id)],
      ).get();
      expect(persisted, hasLength(3));
      expect(persisted.map((row) => row.data['reference_id']).toList(), <String>[
        'w1-old-invoice',
        'w1-new-invoice',
        'w1-receipt-120',
      ]);
      expect(persisted.every((row) => row.data['status'] == 'posted'), isTrue);
      expect(persisted.map((row) => row.data['debit']).toList(), <int>[100, 60, 0]);
      expect(persisted.map((row) => row.data['credit']).toList(), <int>[0, 0, 120]);
    },
  );
}
