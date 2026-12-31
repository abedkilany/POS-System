import 'package:drift/drift.dart' hide isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_aging_service.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';
import 'package:ventio/models/journal_entry.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('supplier aging allocates a later payment FIFO across open purchases', () async {
    final db = VentioDriftDatabase(NativeDatabase.memory());
    await db.initializeFoundation();
    SqliteMigrationManager.useDatabaseForTesting(db);
    addTearDown(SqliteMigrationManager.resetForTesting);

    final payable = await AccountingService.createAccount(
      code: 'M01W2-AGING-AP',
      name: 'M01 W2 aging payable',
      type: 'liability',
      normalBalance: 'credit',
    );
    final inventory = await AccountingService.createAccount(
      code: 'M01W2-AGING-INV',
      name: 'M01 W2 aging inventory',
      type: 'asset',
      normalBalance: 'debit',
    );
    await AccountingService.updateDefaultAccount(
      key: 'default_suppliers_account_id',
      accountId: payable.id,
    );

    Future<void> post({
      required String ref,
      required DateTime date,
      required double payableDebit,
      required double payableCredit,
      required double offsetDebit,
      required double offsetCredit,
    }) async {
      await AccountingService.createPostedEntry(JournalEntryDraft(
        entryDate: date,
        referenceType: 'm01w2_supplier_aging',
        referenceId: ref,
        referenceNo: 'INV-' + ref,
        description: 'M01 W2 $ref',
        lines: <JournalLineDraft>[
          JournalLineDraft(
            accountId: payable.id,
            debit: payableDebit,
            credit: payableCredit,
            partyType: 'supplier',
            partyId: 'm01w2-supplier',
            partyName: 'M01 W2 supplier',
          ),
          JournalLineDraft(
            accountId: inventory.id,
            debit: offsetDebit,
            credit: offsetCredit,
          ),
        ],
      ));
    }

    await post(
      ref: 'older-purchase', date: DateTime.utc(2026, 5, 20),
      payableDebit: 0, payableCredit: 100, offsetDebit: 100, offsetCredit: 0);
    await post(
      ref: 'newer-purchase', date: DateTime.utc(2026, 6, 20),
      payableDebit: 0, payableCredit: 80, offsetDebit: 80, offsetCredit: 0);
    await post(
      ref: 'later-payment', date: DateTime.utc(2026, 7, 1),
      payableDebit: 50, payableCredit: 0, offsetDebit: 0, offsetCredit: 50);

    final journal = await db.customSelect('''
      SELECT je.reference_id, jl.debit, jl.credit
      FROM journal_entries je
      JOIN journal_lines jl ON jl.entry_id = je.id
      WHERE je.reference_type = 'm01w2_supplier_aging'
        AND je.status = 'posted' AND je.deleted_at = '' AND jl.account_id = ?
      ORDER BY je.entry_date
    ''', variables: [Variable<String>(payable.id)]).get();
    expect(journal.map((line) => (
      line.read<String>('reference_id'),
      line.read<double>('debit'),
      line.read<double>('credit'),
    )), [
      ('older-purchase', 0, 100),
      ('newer-purchase', 0, 80),
      ('later-payment', 50, 0),
    ]);

    final report = await AccountingAgingService.supplierAgingReport(
      asOfDate: DateTime.utc(2026, 8, 1),
    );
    // Independently derived FIFO result: the 50 payment closes the oldest
    // 100 purchase first; 50 remains on it and the newer 80 remains untouched.
    expect(report.total, 130);
    expect(report.rows, hasLength(1));
    expect(report.rows.single.partyId, 'm01w2-supplier');
    expect(report.rows.single.days61To90, 50);
    expect(report.rows.single.days31To60, 80);
    expect(report.openDocuments, hasLength(2));
    final amountsByNumber = <String, double>{
      for (final document in report.openDocuments) document.number: document.openAmount,
    };
    expect(amountsByNumber['INV-older-purchase'], 50);
    expect(amountsByNumber['INV-newer-purchase'], 80);
  });
}
