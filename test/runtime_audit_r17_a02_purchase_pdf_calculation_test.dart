import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/pdf.dart';
import 'package:ventio/core/services/posted_document_snapshot_service.dart';
import 'package:ventio/core/services/purchase_pdf_service.dart';
import 'package:ventio/core/utils/currency_utils.dart';
import 'package:ventio/models/purchase.dart';
import 'package:ventio/models/purchase_item.dart';
import 'package:ventio/models/tax_profile.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-R17-A02-PUR014-CA-01 purchase PDF projects frozen line, tax, total, paid and rounded currency amounts',
    () async {
      final store = await support.readyPhase5SqliteStore();
      final profile = store.runtime.profile.copyWith(
        baseCurrency: 'USD',
        defaultSaleInvoiceCurrency: 'LBP',
        usdToLbpRate: 90000,
        taxProfiles: const <TaxProfile>[
          TaxProfile(
            id: 'r17-purchase-vat-10',
            code: 'VAT10',
            name: 'VAT 10%',
            ratePercent: 10,
          ),
        ],
      );
      final purchase = Purchase(
        id: 'r17-purchase-pdf-calculation',
        purchaseNo: 'PO-R17-PDF-CALC',
        supplierId: 'r17-pdf-supplier',
        supplierName: 'R17 PDF supplier',
        date: DateTime.utc(2026, 12, 22),
        status: 'Received',
        paymentStatus: 'partial',
        paymentMethod: 'Cash',
        paidAmount: 5,
        items: const <PurchaseItem>[
          PurchaseItem(
            lineId: 'r17-pdf-line-a',
            productId: 'r17-pdf-product-a',
            productName: 'Weighted tea',
            quantity: 3,
            unitCost: 10.01,
            purchaseUnitName: 'kg',
          ),
          PurchaseItem(
            lineId: 'r17-pdf-line-b',
            productId: 'r17-pdf-product-b',
            productName: 'Single sachet',
            quantity: 2,
            unitCost: 0.025,
            purchaseUnitName: 'each',
          ),
        ],
      );
      final snapshot = PostedDocumentSnapshotService.forPurchase(
        purchase: purchase,
        profile: profile,
        taxProfileIdByProductId: const <String, String>{
          'r17-pdf-product-a': 'r17-purchase-vat-10',
          'r17-pdf-product-b': 'r17-purchase-vat-10',
        },
      );
      final postedPurchase = purchase.copyWith(postedSnapshot: snapshot);

      // Independent arithmetic from fixture quantities and USD reference unit costs:
      // 3 × 10.01 = 30.03; 2 × 0.025 = 0.05; gross inclusive subtotal = 30.08.
      // Inclusive VAT is rounded per line at USD cents: 2.73 + 0.00 = 2.73.
      final amounts = PurchasePdfService.calculateDocumentAmounts(postedPurchase);
      expect(amounts.lineTotals, <double>[30.03, 0.05]);
      expect(amounts.subtotal, 30.08);
      expect(amounts.taxableAmount, 27.35);
      expect(amounts.taxAmount, 2.73);
      expect(amounts.grandTotal, 30.08);
      expect(amounts.paidAmount, 5);
      expect(amounts.balanceDue, 25.08);
      expect(formatUsdReferenceAmount(amounts.grandTotal, profile), 'LBP 2,707,200');
      expect(formatUsdReferenceAmount(amounts.lineTotals[0], profile), 'LBP 2,702,700');
      expect(formatUsdReferenceAmount(amounts.lineTotals[1], profile), 'LBP 4,500');

      final pdf = await PurchasePdfService.buildPurchasePdf(
        purchase: postedPurchase,
        profile: profile,
        locale: const Locale('en'),
        pageFormat: PdfPageFormat.a4,
      );
      expect(pdf.take(4).toList(), <int>[37, 80, 68, 70]);
      expect(pdf.length, greaterThan(1000));
    },
  );
}
