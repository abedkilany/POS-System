import 'dart:typed_data';

import 'package:flutter/material.dart' show Locale;
import 'package:flutter/rendering.dart' show Rect;
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/src/interface.dart';
import 'package:ventio/core/services/invoice_pdf_service.dart';
import 'package:ventio/models/sale.dart';
import 'package:ventio/models/sale_item.dart';
import 'package:ventio/models/store_profile.dart';

// The checked-in package set has no PDF reader capable of decoding TTF subset
// CMaps. The captured print/share bytes therefore do not prove text values.
const _invoicePdfSemanticArtifactGate = 'NOT_RUN';
const _invoicePdfArtifactPath =
    'test/runtime_audit_t01c_next_invoice_documents_test.dart';
const _invoicePdfArtifactSelector =
    '_InvoiceDocumentCapturePlatform.printedBytes and sharedBytes';
const _invoicePdfValuesNotDecoded =
    'formatted item lines, tax/discount labels, currency rounding, and totals are not decoded from the PDF artifact';

class _InvoiceDocumentCapturePlatform extends PrintingPlatform {
  bool shareAccepted = true;
  Uint8List? printedBytes;
  Uint8List? sharedBytes;
  String? sharedFilename;
  int printDispatches = 0;
  int shareDispatches = 0;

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
    printDispatches += 1;
    printedBytes = await onLayout(format);
    return true;
  }

  @override
  Future<bool> sharePdf(
    Uint8List bytes,
    String filename,
    Rect bounds,
    String? subject,
    String? body,
    List<String>? emails,
  ) async {
    shareDispatches += 1;
    sharedBytes = bytes;
    sharedFilename = filename;
    return shareAccepted;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('print and share dispatch the invoice artifact; semantic text remains NOT_RUN',
      () async {
    final defaults = StoreProfile.defaults;
    final profile = defaults.copyWith(
      priceDisplayMode: 'multiple',
      priceDisplayCurrencies: const <String>['USD', 'LBP'],
      currencies: <FinancialCurrency>[
        defaults.currencyByCode('USD'),
        defaults.currencyByCode('LBP').copyWith(
          roundingStep: 1000,
          roundingMethod: 'up',
        ),
      ],
      exchangeRates: <CurrencyExchangeRate>[
        CurrencyExchangeRate(
          id: 't01c-a06-usd-lbp',
          fromCurrency: 'USD',
          toCurrency: 'LBP',
          rate: 1500,
          effectiveAt: DateTime(2020, 1, 1),
        ),
      ],
    );
    final sale = Sale(
      id: 't01c-a06-invoice-document',
      invoiceNo: 'T01C-A06-INVOICE',
      customerName: 'A06 invoice fixture',
      date: DateTime(2026, 2, 3, 10),
      status: 'Paid',
      discount: 3.21,
      items: const <SaleItem>[
        SaleItem(
          productId: 't01c-a06-coffee',
          productName: 'Fixture Coffee',
          quantity: 2,
          unitPrice: 10.01,
        ),
        SaleItem(
          productId: 't01c-a06-tea',
          productName: 'Fixture Tea',
          quantity: 3,
          unitPrice: 4.51,
        ),
      ],
    );
    expect(sale.subtotal, 33.55);
    expect(sale.total, closeTo(30.34, 0.000001));

    final platform = _InvoiceDocumentCapturePlatform();
    final previousPlatform = PrintingPlatform.instance;
    PrintingPlatform.instance = platform;
    try {
      await InvoicePdfService.printInvoice(
        context: null,
        sale: sale,
        profile: profile,
        locale: const Locale('ar'),
      );
      expect(platform.printDispatches, 1);
      expect(
        String.fromCharCodes(platform.printedBytes!.take(5)),
        '%PDF-',
      );

      expect(
        await InvoicePdfService.shareInvoice(
          sale: sale,
          profile: profile,
          locale: const Locale('en'),
        ),
        isTrue,
      );
      expect(platform.shareDispatches, 1);
      expect(platform.sharedFilename, 'T01C-A06-INVOICE.pdf');
      expect(String.fromCharCodes(platform.sharedBytes!.take(5)), '%PDF-');

      platform.shareAccepted = false;
      expect(
        await InvoicePdfService.shareInvoice(
          sale: sale,
          profile: profile,
          locale: const Locale('en'),
        ),
        isFalse,
      );
      expect(platform.shareDispatches, 2);
      expect(_invoicePdfSemanticArtifactGate, 'NOT_RUN');
      expect(_invoicePdfArtifactPath,
          'test/runtime_audit_t01c_next_invoice_documents_test.dart');
      expect(_invoicePdfArtifactSelector,
          contains('printedBytes and sharedBytes'));
      expect(_invoicePdfValuesNotDecoded,
          contains('are not decoded from the PDF artifact'));
    } finally {
      PrintingPlatform.instance = previousPlatform;
    }
  });
}
