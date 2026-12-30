import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart' show Locale;
import 'package:flutter/rendering.dart' show Rect;
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/src/interface.dart';
import 'package:ventio/core/services/print_service.dart';
import 'package:ventio/core/services/invoice_pdf_service.dart';
import 'package:ventio/models/sale.dart';
import 'package:ventio/models/sale_item.dart';
import 'package:ventio/models/store_profile.dart';

import 'helpers/runtime_audit_pdf_text.dart';

class _InvoiceDocumentCapturePlatform extends PrintingPlatform {
  bool shareAccepted = true;
  Object? shareThrown;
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
    if (shareThrown != null) throw shareThrown!;
    return shareAccepted;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('SAL-019 sales caller scopes replay and requires explicit fresh re-share',
      () {
    final source =
        File('lib/features/sales/sales_page_invoice_workflows.dart')
            .readAsStringSync();
    expect(source, contains("'action': 'share_invoice'"));
    expect(source, contains('PrintIntentReceiptService.dispatch('));
    expect(source, contains('PrintIntentReceiptService.isAccepted('));
    expect(source, contains('InvoicePdfService.shareInvoiceWithOutcome('));
    expect(source, contains('freshIntent = true'));
    expect(source, contains('Share invoice again?'));
    expect(source, contains('resend != true'));
    expect(source, contains('PrintDispatchOutcome.rejected'));
    expect(source, contains('_activeSaleInvoiceShares'));
  });

  test('print and share preserve invoice calculations in the PDF artifact',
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
      final sharedText = decodeRuntimeAuditPdfText(platform.sharedBytes!);
      expect(sharedText, contains('Fixture Coffee'));
      expect(sharedText, contains('Fixture Tea'));
      expect(sharedText, contains('10.01'));
      expect(sharedText, contains('20.02'));
      expect(sharedText, contains('33.55'));
      expect(sharedText, contains('3.21'));
      expect(sharedText, contains('30.34'));
      expect(sharedText, contains('31000'));
      expect(sharedText, contains('21000'));
      expect(sharedText, contains('51000'));
      expect(sharedText, contains('5000'));
      expect(sharedText, contains('46000'));

      expect(
        await InvoicePdfService.shareInvoiceWithOutcome(
          sale: sale,
          profile: profile,
          locale: const Locale('en'),
        ),
        PrintDispatchOutcome.accepted,
      );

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
      expect(
        await InvoicePdfService.shareInvoiceWithOutcome(
          sale: sale,
          profile: profile,
          locale: const Locale('en'),
        ),
        PrintDispatchOutcome.rejected,
      );
      platform.shareThrown = StateError('share response was lost');
      expect(
        await InvoicePdfService.shareInvoiceWithOutcome(
          sale: sale,
          profile: profile,
          locale: const Locale('en'),
        ),
        PrintDispatchOutcome.unknown,
      );
      expect(platform.shareDispatches, 5);
    } finally {
      PrintingPlatform.instance = previousPlatform;
    }
  });
}
