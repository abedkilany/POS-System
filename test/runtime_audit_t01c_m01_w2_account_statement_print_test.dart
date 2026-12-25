import 'dart:typed_data';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/src/callback.dart';
import 'package:printing/src/interface.dart';
import 'package:printing/src/output_type.dart';
import 'package:printing/src/printer.dart';
import 'package:ventio/core/services/account_statement_pdf_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

class _StatementPrintObserver extends PrintingPlatform {
  int calls = 0;
  final List<Uint8List> documents = <Uint8List>[];

  @override
  Future<bool> layoutPdf(
    Printer? printer,
    LayoutCallback onLayout,
    String name,
    PdfPageFormat format,
    bool dynamicLayout,
    bool usePrinterSettings,
    OutputType outputType,
    bool forceCustomPrintPaper,
    bool windowsModernDialog,
  ) async {
    calls += 1;
    documents.add(await onLayout(format));
    return true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('Only statement print dispatch is observed.');
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'customer account statement builds and dispatches a PDF for the requested period',
    () async {
      final store = await support.readyPhase5SqliteStore();
      final from = DateTime(2025, 4, 1);
      final to = DateTime(2025, 4, 30, 23, 59, 59, 999);
      final db = SqliteMigrationManager.database!;
      final createdAt = DateTime(2025, 4, 12).toIso8601String();
      final fixtures = <({
        String id,
        String reference,
        String date,
        double debit,
      })>[
        (
          id: 'm01-w2-statement-in-period',
          reference: 'M01-W2-STATEMENT-01',
          date: DateTime(2025, 4, 12).toIso8601String(),
          debit: 125,
        ),
        (
          id: 'm01-w2-statement-out-of-period',
          reference: 'M01-W2-STATEMENT-OUTSIDE',
          date: DateTime(2025, 5, 1).toIso8601String(),
          debit: 900,
        ),
      ];
      for (final fixture in fixtures) {
        await db.customInsert('''
          INSERT INTO account_transactions
            (id, entity_type, created_at, updated_at, deleted_at, device_id,
             sync_status, store_id, branch_id, version,
             last_modified_by_device_id, sort_index, account_type, account_id,
             account_name, transaction_date, transaction_type, reference_id,
             reference_no, debit, credit, currency, payment_method, note)
          VALUES (?, 'account_transaction', ?, ?, '', ?, 'synced', ?, ?, 1,
             ?, 1, 'customer', 'm01-w2-statement-customer',
             'M01 W2 Statement Customer', ?, 'sale', ?, ?, ?, 0, 'USD', '', '')
          ''', variables: <Variable<Object>>[
          Variable<String>(fixture.id),
          Variable<String>(createdAt),
          Variable<String>(createdAt),
          Variable<String>(store.runtime.identity.deviceId),
          Variable<String>(store.runtime.identity.storeId),
          Variable<String>(store.runtime.identity.branchId),
          Variable<String>(store.runtime.identity.deviceId),
          Variable<String>(fixture.date),
          Variable<String>(fixture.id),
          Variable<String>(fixture.reference),
          Variable<double>(fixture.debit),
        ]);
      }
      await store.accounting.refreshFromSqlite();
      final rows = store.accounting.transactionsForAccount(
        'customer',
        'm01-w2-statement-customer',
      );
      expect(rows, hasLength(2));
      expect(
        rows.map((row) => row.referenceNo),
        contains('M01-W2-STATEMENT-01'),
      );
      expect(
        rows.map((row) => row.referenceNo),
        contains('M01-W2-STATEMENT-OUTSIDE'),
      );
      final observer = _StatementPrintObserver();
      final previousPlatform = PrintingPlatform.instance;
      PrintingPlatform.instance = observer;
      addTearDown(() => PrintingPlatform.instance = previousPlatform);

      await AccountStatementPdfService.printAccountStatement(
        accountType: 'customer',
        accountName: 'M01 W2 Statement Customer',
        transactions: rows,
        from: from,
        to: to,
        profile: store.runtime.profile,
        locale: const Locale('en'),
      );

      expect(observer.calls, 1);
      expect(observer.documents, hasLength(1));
      expect(String.fromCharCodes(observer.documents.single), startsWith('%PDF-'));
    },
  );
}
