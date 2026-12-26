import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/barcode_label_pdf_service.dart';
import 'package:ventio/models/product.dart';
import 'package:ventio/models/store_profile.dart';

void main() {
  test(
    'AUD-T01C-M02-W3-BAR-002-X-01 show-price option changes the emitted label PDF',
    () async {
      final product = Product(
        id: 'm02-w3-label-product',
        name: 'Label price witness',
        code: 'M02-W3-LABEL',
        price: 32.75,
        originalPrice: 32.75,
        cost: 11,
        stock: 4,
        category: 'Audit fixtures',
        barcode: 'M02-W3-LABEL-001',
      );
      final item = BarcodeLabelItem(
        product: product,
        quantity: 1,
        price: 32.75,
        priceCurrency: 'USD',
      );

      final hiddenPricePdf = await BarcodeLabelPdfService.buildPdf(
        items: <BarcodeLabelItem>[item],
        profile: StoreProfile.defaults,
        options: const BarcodeLabelPrintOptions(showPrice: false),
      );
      final shownPricePdf = await BarcodeLabelPdfService.buildPdf(
        items: <BarcodeLabelItem>[item],
        profile: StoreProfile.defaults,
        options: const BarcodeLabelPrintOptions(showPrice: true),
      );

      expect(hiddenPricePdf, isNotEmpty);
      expect(shownPricePdf, isNotEmpty);
      expect(shownPricePdf, isNot(equals(hiddenPricePdf)));
      expect(
        String.fromCharCodes(shownPricePdf),
        contains('/Count 1'),
      );
      expect(
        String.fromCharCodes(hiddenPricePdf),
        contains('/Count 1'),
      );
    },
  );
}
