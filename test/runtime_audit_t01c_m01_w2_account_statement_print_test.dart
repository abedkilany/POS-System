import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/src/callback.dart';
import 'package:printing/src/interface.dart';
import 'package:printing/src/output_type.dart';
import 'package:printing/src/printer.dart';
import 'package:ventio/core/services/account_statement_pdf_service.dart';
import 'package:ventio/models/account_transaction.dart';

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
      final rows = <AccountTransaction>[
        AccountTransaction(
          id: 'm01-w2-statement-in-period',
          accountType: 'customer',
          accountId: 'm01-w2-statement-customer',
          accountName: 'M01 W2 Statement Customer',
          date: DateTime(2025, 4, 12),
          type: 'sale',
          referenceId: 'sale-m01-w2-statement',
          referenceNo: 'M01-W2-STATEMENT-01',
          debit: 125,
        ),
        AccountTransaction(
          id: 'm01-w2-statement-out-of-period',
          accountType: 'customer',
          accountId: 'm01-w2-statement-customer',
          accountName: 'M01 W2 Statement Customer',
          date: DateTime(2025, 5, 1),
          type: 'sale',
          referenceId: 'sale-m01-w2-statement-outside',
          referenceNo: 'M01-W2-STATEMENT-OUTSIDE',
          debit: 900,
        ),
      ];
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
