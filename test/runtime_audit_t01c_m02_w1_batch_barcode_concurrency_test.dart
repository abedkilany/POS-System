import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/barcode/barcode_labels_page.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Widget _barcodePage(AppStore store) => MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
      home: Scaffold(body: BarcodeLabelsPage(store: store)),
    );

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'AUD-T01C-M02-W1-BAR-003-C-01 overlapping confirmed batches preserve unique durable barcodes',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      for (final suffix in const <String>['a', 'b']) {
        await store.catalog.addOrUpdateProduct(support.phase5Product(
          id: 'm02-w1-concurrent-barcode-$suffix',
          code: 'M02-W1-CBAR-$suffix',
          name: 'M02 concurrent barcode $suffix',
          stock: 0,
        ));
      }
      await tester.pumpWidget(_barcodePage(store));
      await tester.pumpAndSettle();
      final page = tester.element(find.byType(BarcodeLabelsPage));
      final labels = AppLocalizations.of(page);
      final button = tester.widget<OutlinedButton>(
        find.widgetWithText(
          OutlinedButton,
          labels.text('generate_missing_barcodes'),
        ),
      );
      final onPressed = button.onPressed!;
      onPressed();
      onPressed();
      await tester.pumpAndSettle();
      expect(find.text(labels.text('confirm')), findsNWidgets(2));

      await tester.tap(find.text(labels.text('confirm')).last);
      await tester.pumpAndSettle();
      await tester.tap(find.text(labels.text('confirm')).last);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      final targetProducts = store.catalog.products
          .where((product) => product.id.startsWith('m02-w1-concurrent-barcode-'))
          .toList();
      expect(targetProducts, hasLength(2));
      expect(targetProducts.every((product) => product.barcode.isNotEmpty), isTrue);
      expect(
        targetProducts.map((product) => product.barcode).toSet(),
        hasLength(2),
      );
      final durableRows = await SqliteMigrationManager.database!.customSelect(
        '''
        SELECT id, barcode FROM products
        WHERE id LIKE 'm02-w1-concurrent-barcode-%'
        ORDER BY id
        ''',
      ).get();
      expect(durableRows, hasLength(2));
      expect(durableRows.every((row) => row.read<String>('barcode').isNotEmpty),
          isTrue);
      expect(
        durableRows.map((row) => row.read<String>('barcode')).toSet(),
        hasLength(2),
      );
    },
  );
}
