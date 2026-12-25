import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/src/callback.dart';
import 'package:printing/src/interface.dart';
import 'package:printing/src/output_type.dart';
import 'package:printing/src/printer.dart';
import 'package:ventio/core/services/invoice_pdf_service.dart';
import 'package:ventio/models/credit_note.dart';
import 'package:ventio/models/sale.dart';
import 'package:ventio/models/sale_item.dart';
import 'package:ventio/models/store_profile.dart';

class _SalesPrintObserver extends PrintingPlatform {
  final List<String> names = <String>[];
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
    names.add(name);
    documents.add(await onLayout(format));
    return true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('Only sales print dispatch is observed.');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('sales invoice and credit note print dispatch produce PDF documents',
      () async {
    final observer = _SalesPrintObserver();
    final previousPlatform = PrintingPlatform.instance;
    PrintingPlatform.instance = observer;
    addTearDown(() => PrintingPlatform.instance = previousPlatform);
    final profile = StoreProfile.defaults.copyWith(name: 'M01 W2 Store');
    final sale = Sale(
      id: 'm01-w2-print-sale',
      invoiceNo: 'M01-W2-INV-001',
      customerName: 'M01 W2 Customer',
      date: DateTime(2025, 4, 12),
      status: 'Paid',
      discount: 2,
      items: const <SaleItem>[
        SaleItem(
          productId: 'm01-w2-print-product',
          productName: 'M01 W2 Printable Item',
          unitPrice: 10,
          quantity: 2,
          unitCost: 4,
        ),
      ],
    );
    final creditNote = CreditNote(
      id: 'm01-w2-print-credit-note',
      creditNoteNo: 'M01-W2-CN-001',
      originalSaleId: sale.id,
      originalInvoiceNo: sale.invoiceNo,
      customerName: sale.customerName,
      customerId: sale.customerId,
      date: DateTime(2025, 4, 13),
      items: sale.items,
      amount: 18,
    );

    await InvoicePdfService.printInvoice(sale: sale, profile: profile);
    await InvoicePdfService.printSaleReturn(
      creditNote: creditNote,
      profile: profile,
    );

    expect(observer.names, <String>[
      sale.invoiceNo,
      creditNote.creditNoteNo,
    ]);
    expect(observer.documents, hasLength(2));
    for (final document in observer.documents) {
      expect(String.fromCharCodes(document), startsWith('%PDF-'));
    }
  });
}
