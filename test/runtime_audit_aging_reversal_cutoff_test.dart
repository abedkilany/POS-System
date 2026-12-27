import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_aging_service.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';
import 'package:ventio/models/aging_report.dart';
import 'package:ventio/models/journal_entry.dart';

const _referenceType = 'audit_aging_credit_document';

Future<String> _postDebt({
  required String id,
  required DateTime date,
  required String controlAccount,
  required String offsetAccount,
  required String partyType,
  required double controlDebit,
  required double controlCredit,
}) {
  return AccountingService.createPostedEntry(
    JournalEntryDraft(
      entryDate: date,
      referenceType: _referenceType,
      referenceId: id,
      referenceNo: 'INV-$id',
      description: 'Aging cutoff fixture $id',
      lines: [
        JournalLineDraft(
          accountId: controlAccount,
          debit: controlDebit,
          credit: controlCredit,
          partyType: partyType,
          partyId: 'audit-$partyType',
          partyName: 'Audit $partyType',
        ),
        JournalLineDraft(
          accountId: offsetAccount,
          debit: controlCredit,
          credit: controlDebit,
        ),
      ],
    ),
  );
}

Map<String, Object> _agingSnapshot(AgingReportResult report) => {
      'total': report.total,
      'current': report.current,
      '1–30 days': report.days1To30,
      '31–60 days': report.days31To60,
      '61–90 days': report.days61To90,
      'over 90 days': report.over90,
      'parties': report.rows
          .map((row) => (row.partyId, row.partyName, row.total))
          .toList(),
      'open documents': report.openDocuments
          .map((doc) => (
                doc.id,
                doc.number,
                doc.partyId,
                doc.originalAmount,
                doc.openAmount,
                doc.bucketLabel,
              ))
          .toSet(),
    };

void main() {
  late VentioDriftDatabase db;

  setUp(() async {
    db = VentioDriftDatabase(NativeDatabase.memory());
    SqliteMigrationManager.useDatabaseForTesting(db);
    await db.initializeFoundation();
  });

  tearDown(SqliteMigrationManager.resetForTesting);

  Future<void> exerciseCutoff({
    required String party,
    required String controlRole,
    required String offsetRole,
    required bool debitNormal,
    required double reversedAmount,
    required double survivingAmount,
    required double historicalTotal,
    required Future<AgingReportResult> Function({DateTime? asOfDate}) aging,
  }) async {
    final control = await AccountingService.resolveAccountRole(controlRole);
    final offset = await AccountingService.resolveAccountRole(offsetRole);
    expect(control, isNotEmpty);
    expect(offset, isNot(control));
    expect(offset, isNotEmpty);

    final now = DateTime.now().toUtc();
    final cutoff = now.subtract(const Duration(days: 5));
    final laterCutoff = now.add(const Duration(days: 1));
    // The surviving document is older. Treating the reversal as an
    // unallocated payment would clear this wrong document first under FIFO.
    final survivingId = '$party-survives';
    final reversedId = '$party-reversed-later';
    await _postDebt(
      id: survivingId,
      date: now.subtract(const Duration(days: 52)),
      controlAccount: control,
      offsetAccount: offset,
      partyType: party,
      controlDebit: debitNormal ? survivingAmount : 0,
      controlCredit: debitNormal ? 0 : survivingAmount,
    );
    final originalJournalId = await _postDebt(
      id: reversedId,
      date: now.subtract(const Duration(days: 15)),
      controlAccount: control,
      offsetAccount: offset,
      partyType: party,
      controlDebit: debitNormal ? reversedAmount : 0,
      controlCredit: debitNormal ? 0 : reversedAmount,
    );

    final historyBefore = await aging(asOfDate: cutoff);
    await AccountingService.reverseEntryForReference(
      referenceType: _referenceType,
      referenceId: reversedId,
      reason: 'Reversal after historical cutoff',
    );
    final reversal = await db.customSelect(
      '''
      SELECT reversal.entry_date, original.reversed_by_entry_id,
             reversal.id, line.party_id, line.debit, line.credit
      FROM journal_entries original
      JOIN journal_entries reversal ON reversal.reversed_entry_id = original.id
      JOIN journal_lines line ON line.entry_id = reversal.id
      WHERE original.id = ? AND line.account_id = ?
        AND reversal.status = 'posted' AND reversal.deleted_at = ''
      ''',
      variables: <Variable<Object>>[
        Variable<String>(originalJournalId),
        Variable<String>(control),
      ],
    ).getSingle();
    final reversalDate = DateTime.parse(reversal.read<String>('entry_date'));
    expect(reversalDate.isAfter(cutoff), isTrue);
    expect(reversalDate.isBefore(laterCutoff), isTrue);
    expect(
      reversal.read<String>('reversed_by_entry_id'),
      reversal.read<String>('id'),
    );
    expect(reversal.read<String>('party_id'), 'audit-$party');
    expect(reversal.read<double>('debit'), debitNormal ? 0 : reversedAmount);
    expect(reversal.read<double>('credit'), debitNormal ? reversedAmount : 0);

    final pastLedger = await AccountingService.generalLedgerReport(
      accountId: control,
      to: cutoff,
    );
    final laterLedger = await AccountingService.generalLedgerReport(
      accountId: control,
      to: laterCutoff,
    );
    final historical = await aging(asOfDate: cutoff);
    final later = await aging(asOfDate: laterCutoff);
    final onReversalDay = await aging(asOfDate: reversalDate);
    expect(_agingSnapshot(onReversalDay), _agingSnapshot(later));
    final survivingDocument = (
      survivingId,
      'INV-$survivingId',
      'audit-$party',
      survivingAmount,
      survivingAmount,
      '31_60',
    );
    final pastExpected = {
      'total': historicalTotal,
      'current': 0.0,
      '1–30 days': reversedAmount,
      '31–60 days': survivingAmount,
      '61–90 days': 0.0,
      'over 90 days': 0.0,
      'parties': [('audit-$party', 'Audit $party', historicalTotal)],
      'open documents': {
        survivingDocument,
        (
          reversedId,
          'INV-$reversedId',
          'audit-$party',
          reversedAmount,
          reversedAmount,
          '0_30',
        ),
      },
    };
    expect(
      {
        'ledger at historical cutoff': pastLedger.single.closingBalance,
        'ledger after reversal': laterLedger.single.closingBalance,
        'report before reversal was posted': _agingSnapshot(historyBefore),
        'historical report after reversal': _agingSnapshot(historical),
        'report after reversal cutoff': _agingSnapshot(later),
      },
      {
        'ledger at historical cutoff': historicalTotal,
        'ledger after reversal': survivingAmount,
        'report before reversal was posted': pastExpected,
        'historical report after reversal': pastExpected,
        'report after reversal cutoff': {
          'total': survivingAmount,
          'current': 0.0,
          '1–30 days': 0.0,
          '31–60 days': survivingAmount,
          '61–90 days': 0.0,
          'over 90 days': 0.0,
          'parties': [('audit-$party', 'Audit $party', survivingAmount)],
          'open documents': {survivingDocument},
        },
      },
    );
  }

  test('customer aging preserves a receivable until its reversal date', () async {
    await exerciseCutoff(
      party: 'customer',
      controlRole: 'accounts_receivable',
      offsetRole: 'sales_revenue',
      debitNormal: true,
      reversedAmount: 100,
      survivingAmount: 35,
      historicalTotal: 135,
      aging: AccountingAgingService.customerAgingReport,
    );
  });

  test('supplier aging preserves a payable until its reversal date', () async {
    await exerciseCutoff(
      party: 'supplier',
      controlRole: 'accounts_payable',
      offsetRole: 'inventory_merchandise',
      debitNormal: false,
      reversedAmount: 200,
      survivingAmount: 55,
      historicalTotal: 255,
      aging: AccountingAgingService.supplierAgingReport,
    );
  });
}
