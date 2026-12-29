import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/product_barcode_generator.dart';

String _source(String path) =>
    File(path).readAsStringSync().replaceAll('\r\n', '\n');

void main() {
  test(
    'overlapping product, unit, and quick-purchase drafts reserve unique barcodes',
    () async {
      final generator = ProductBarcodeGenerator(
        microsecondClock: () => 123456789,
      );
      final codes = await Future.wait(<Future<String>>[
        Future<String>(() => generator.generate()),
        Future<String>(() => generator.generate()),
        Future<String>(() => generator.generate()),
      ]);
      expect(codes.toSet(), hasLength(3));
      expect(codes, everyElement(matches(RegExp(r'^\d{13}$'))));

      final productSource = _source(
        'lib/features/products/products_page_methods_03.dart',
      );
      final unitSource = _source(
        'lib/features/products/products_page_components_04.dart',
      );
      final purchaseSource = _source(
        'lib/features/purchases/purchases_page_dialog_actions_01.dart',
      );
      expect(productSource, contains('ProductBarcodeGenerator.shared.generate'));
      expect(unitSource, contains('ProductBarcodeGenerator.shared.generate'));
      expect(
        purchaseSource,
        contains('ProductBarcodeGenerator.shared.generate'),
      );
    },
  );
}
