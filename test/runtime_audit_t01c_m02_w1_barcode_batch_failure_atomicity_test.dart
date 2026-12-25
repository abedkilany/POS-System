import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/features/barcode/barcode_labels_page.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'AUD-T01C-M02-W1-BAR-003-FA-01 later missing-barcode write failure leaves earlier product committed and current cache changed',
    (tester) async {
      final store = (await tester.runAsync(support.readyPhase5SqliteStore))!;
      final database = SqliteMigrationManager.database!;
      const firstId = 'm02-w1-barcode-failure-first';
      const secondId = 'm02-w1-barcode-failure-second';
      await tester.runAsync(() async {
        await store.catalog.addOrUpdateProduct(
          support.phase5Product(
            id: firstId,
            code: 'M02-BAR-FAIL-1',
            name: 'First missing barcode',
            stock: 0,
            cost: 1,
          ).copyWith(barcode: ''),
        );
        await store.catalog.addOrUpdateProduct(
          support.phase5Product(
            id: secondId,
            code: 'M02-BAR-FAIL-2',
            name: 'Second missing barcode',
            stock: 0,
            cost: 1,
          ).copyWith(barcode: ''),
        );
      });

      const trigger = 'audit_m02_w1_reject_second_barcode_product_write';
      await database.customStatement('''
        CREATE TRIGGER $trigger
        BEFORE INSERT ON product
        WHEN NEW.id = '$secondId'
        BEGIN
          SELECT RAISE(ABORT, 'injected second missing-barcode write failure');
        END;
      ''');

      try {
        await tester.pumpWidget(MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
          home: BarcodeLabelsPage(store: store),
        ));
        await tester.pumpAndSettle();
        final labels = AppLocalizations.of(
          tester.element(find.byType(BarcodeLabelsPage)),
        );
        await tester.tap(find.text(labels.text('generate_missing_barcodes')));
        await tester.pumpAndSettle();
        await tester.tap(
          find.widgetWithText(FilledButton, labels.text('confirm')),
        );
        await tester.pumpAndSettle();
        final caught = tester.takeException();

        final firstCached = store.catalog.products
            .singleWhere((product) => product.id == firstId);
        final secondCached = store.catalog.products
            .singleWhere((product) => product.id == secondId);
        final durable = await BusinessSqliteStore.readProducts(database);
        final firstDurable = durable.singleWhere((product) => product.id == firstId);
        final secondDurable = durable.singleWhere((product) => product.id == secondId);

        expect(caught, isNotNull);
        expect(firstCached.barcode, isNotEmpty);
        expect(firstDurable.barcode, firstCached.barcode);
        expect(secondCached.barcode, isNotEmpty);
        expect(secondDurable.barcode, isEmpty);
      } finally {
        await database.customStatement('DROP TRIGGER IF EXISTS $trigger');
      }
    },
  );
}
