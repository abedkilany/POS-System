import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/features/products/products_page.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

String _source(String path) =>
    File(path).readAsStringSync().replaceAll('\r\n', '\n');

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'AUD-T01C-R12-A02-W2-BAR004-CONC-01 rapid barcode requests reserve every live draft value',
    (tester) async {
      final store = await support.readyPhase5SqliteStore();
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: const <Locale>[Locale('en')],
          home: ProductsPage(store: store),
        ),
      );
      await tester.pumpAndSettle();
      final pageContext = tester.element(find.byType(ProductsPage));
      final tr = AppLocalizations.of(pageContext);
      await tester.tap(find.text(tr.text('add_product')));
      await tester.pumpAndSettle();

      final barcodeField = find.byWidgetPredicate(
        (widget) =>
            widget is TextFormField &&
            widget.decoration?.labelText == tr.text('barcode'),
      );
      final generateButton = find.text(tr.text('generate_barcode')).first;
      final controller = tester.widget<TextFormField>(barcodeField).controller!;
      await tester.tap(generateButton);
      await tester.pump();
      final firstDraft = controller.text;
      await tester.tap(generateButton);
      await tester.pump();
      final secondDraft = controller.text;
      expect(firstDraft, isNotEmpty);
      expect(secondDraft, isNotEmpty);
      expect(secondDraft, isNot(firstDraft));

      final baseSource =
          _source('lib/features/products/products_page_methods_03.dart');
      final unitsSource =
          _source('lib/features/products/products_page_components_04.dart');
      final purchaseSource = _source(
        'lib/features/purchases/purchases_page_dialog_actions_01.dart',
      );

      final baseDraft = baseSource.indexOf(
        'final pendingBarcode = barcodeController.text.trim();',
      );
      final baseLoop = baseSource.indexOf('} while (used.contains(value));');
      expect(baseDraft, greaterThanOrEqualTo(0));
      expect(baseDraft, lessThan(baseLoop));
      expect(
        baseSource.substring(baseDraft, baseLoop),
        contains('used.add(pendingBarcode)'),
      );

      expect(
        unitsSource,
        contains('...saleUnits.map((item) => item.barcode.trim())'),
      );
      expect(unitsSource, contains('unit.barcode = value;'));
      expect(unitsSource, contains('onChanged(List<_SaleUnitDraft>.from(saleUnits))'));

      final purchaseDraft = purchaseSource.indexOf(
        'final pendingBarcode = barcodeQuickController.text.trim();',
      );
      final purchaseLoop =
          purchaseSource.indexOf('} while (used.contains(value));', purchaseDraft);
      expect(purchaseDraft, greaterThanOrEqualTo(0));
      expect(purchaseLoop, greaterThan(purchaseDraft));
      expect(
        purchaseSource.substring(purchaseDraft, purchaseLoop),
        contains('used.add(pendingBarcode)'),
      );
    },
  );
}
