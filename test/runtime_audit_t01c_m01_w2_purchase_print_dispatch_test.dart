import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/src/callback.dart';
import 'package:printing/src/interface.dart';
import 'package:printing/src/output_type.dart';
import 'package:printing/src/printer.dart';
import 'package:ventio/core/services/purchase_pdf_service.dart';
import 'package:ventio/models/purchase.dart';
import 'package:ventio/models/purchase_item.dart';
import 'package:ventio/models/store_profile.dart';

class _PurchasePrintObserver extends PrintingPlatform {
  int calls = 0;
  String? name;
  Uint8List? document;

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
    this.name = name;
    document = await onLayout(format);
    return true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('Only purchase print dispatch is observed.');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('purchase print action dispatches its purchase document', () async {
    final observer = _PurchasePrintObserver();
    final previousPlatform = PrintingPlatform.instance;
    PrintingPlatform.instance = observer;
    addTearDown(() => PrintingPlatform.instance = previousPlatform);
    final purchase = Purchase(
      id: 'm01-w2-purchase-print',
      purchaseNo: 'M01-W2-PO-001',
      supplierId: 'm01-w2-purchase-supplier',
      supplierName: 'M01 W2 Purchase Supplier',
      date: DateTime(2025, 4, 12),
      status: 'Received',
      items: const <PurchaseItem>[
        PurchaseItem(
          productId: 'm01-w2-purchase-product',
          productName: 'M01 W2 Purchase Item',
          quantity: 2,
          unitCost: 18,
        ),
      ],
    );

    await PurchasePdfService.printPurchase(
      purchase: purchase,
      profile: StoreProfile.defaults.copyWith(name: 'M01 W2 Store'),
      locale: const Locale('en'),
    );

    expect(observer.calls, 1);
    expect(observer.name, purchase.purchaseNo);
    expect(String.fromCharCodes(observer.document!), startsWith('%PDF-'));
  });
}
