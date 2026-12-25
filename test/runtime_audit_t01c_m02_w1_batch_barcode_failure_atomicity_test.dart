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
    'AUD-T01C-M02-W1-BAR-003-FA-01 later batch write failure exposes prior and failed row state',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      await store.catalog.addOrUpdateProduct(support.phase5Product(
        id: 'm02-w1-barcode-batch-a',
        code: 'M02-W1-BAR-BATCH-A',
        name: 'M02 barcode batch A',
        stock: 0,
      ));
      await store.catalog.addOrUpdateProduct(support.phase5Product(
        id: 'm02-w1-barcode-batch-b',
        code: 'M02-W1-BAR-BATCH-B',
        name: 'M02 barcode batch B',
        stock: 0,
      ));
      final database = SqliteMigrationManager.database!;
      await database.customStatement('''
        CREATE TRIGGER w1_reject_barcode_batch_b_insert
        BEFORE INSERT ON products
        WHEN NEW.id = 'm02-w1-barcode-batch-b' AND COALESCE(NEW.barcode, '') <> ''
        BEGIN
          SELECT RAISE(ABORT, 'injected M02-W1 later barcode batch failure');
        END
      ''');
      await database.customStatement('''
        CREATE TRIGGER w1_reject_barcode_batch_b_update
        BEFORE UPDATE OF barcode ON products
        WHEN OLD.id = 'm02-w1-barcode-batch-b' AND COALESCE(NEW.barcode, '') <> ''
        BEGIN
          SELECT RAISE(ABORT, 'injected M02-W1 later barcode batch failure');
        END
      ''');
      addTearDown(() async {
        await database.customStatement(
          'DROP TRIGGER IF EXISTS w1_reject_barcode_batch_b_insert',
        );
        await database.customStatement(
          'DROP TRIGGER IF EXISTS w1_reject_barcode_batch_b_update',
        );
      });

      await tester.pumpWidget(_barcodePage(store));
      await tester.pumpAndSettle();
      final labels = AppLocalizations.of(
        tester.element(find.byType(BarcodeLabelsPage)),
      );
      await tester.tap(find.text(labels.text('generate_missing_barcodes')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(labels.text('confirm')));
      await tester.pump();
      await tester.pumpAndSettle();
      final failure = tester.takeException();
      expect(failure, isNotNull);

      final memoryA = store.catalog.products
          .singleWhere((product) => product.id == 'm02-w1-barcode-batch-a');
      final memoryB = store.catalog.products
          .singleWhere((product) => product.id == 'm02-w1-barcode-batch-b');
      expect(memoryA.barcode, isNotEmpty);
      expect(memoryB.barcode, isNotEmpty);
      final durableRows = await database.customSelect(
        '''
        SELECT id, barcode FROM products
        WHERE id IN ('m02-w1-barcode-batch-a', 'm02-w1-barcode-batch-b')
        ''',
      ).get();
      expect(durableRows, hasLength(2));
      final durableBarcodeById = <String, String>{
        for (final row in durableRows)
          row.read<String>('id'): row.read<String>('barcode'),
      };
      expect(durableBarcodeById['m02-w1-barcode-batch-a'], memoryA.barcode);
      expect(durableBarcodeById['m02-w1-barcode-batch-b'], isEmpty);
      expect(
        memoryB.barcode,
        isNot(durableBarcodeById['m02-w1-barcode-batch-b']),
      );

      final cachedUpdateEvents = store.sync.changes
          .where((change) =>
              change.entityType == 'product' &&
              change.operation == 'update' &&
              <String>{
                'm02-w1-barcode-batch-a',
                'm02-w1-barcode-batch-b',
              }.contains(change.entityId))
          .toList();
      expect(cachedUpdateEvents.map((change) => change.entityId).toSet(), {
        'm02-w1-barcode-batch-a',
        'm02-w1-barcode-batch-b',
      });
      final durableUpdateEvents = await database.customSelect(
        '''SELECT entity_id FROM sync_events
           WHERE entity_type = 'product' AND operation = 'update'
             AND entity_id IN (
               'm02-w1-barcode-batch-a', 'm02-w1-barcode-batch-b'
             )''',
      ).get();
      expect(
        durableUpdateEvents.map((row) => row.read<String>('entity_id')).toSet(),
        {'m02-w1-barcode-batch-a'},
      );

      await database.customStatement(
        'DROP TRIGGER IF EXISTS w1_reject_barcode_batch_b_insert',
      );
      await database.customStatement(
        'DROP TRIGGER IF EXISTS w1_reject_barcode_batch_b_update',
      );
      await store.runtime.reloadAllAfterDatabaseChange();
      final reloadedA = store.catalog.products.singleWhere(
        (product) => product.id == 'm02-w1-barcode-batch-a',
      );
      final reloadedB = store.catalog.products.singleWhere(
        (product) => product.id == 'm02-w1-barcode-batch-b',
      );
      expect(reloadedA.barcode, durableBarcodeById['m02-w1-barcode-batch-a']);
      expect(reloadedB.barcode, isEmpty);
    },
  );
}
