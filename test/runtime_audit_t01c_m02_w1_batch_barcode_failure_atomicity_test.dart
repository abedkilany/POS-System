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
    'AUD-T01C-M02-W1-BAR-003 batch failure rolls back all product and outbox state',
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
      final settingsBefore = (await database.customSelect(
        "SELECT value FROM settings WHERE key = 'products_v4'",
      ).getSingle()).data['value'];
      final mirrorBefore = (await database.customSelect(
        "SELECT value FROM local_key_values WHERE key = 'products_v4'",
      ).getSingle()).data['value'];
      final cachedEventsBefore = store.sync.changes
          .where((change) =>
              change.entityType == 'product' &&
              <String>{
                'm02-w1-barcode-batch-a',
                'm02-w1-barcode-batch-b',
              }.contains(change.entityId))
          .length;
      final durableEventsBefore = (await database.customSelect(
        """SELECT COUNT(*) AS n FROM sync_events
           WHERE entity_type = 'product' AND entity_id IN (
             'm02-w1-barcode-batch-a', 'm02-w1-barcode-batch-b'
           )""",
      ).getSingle()).data['n'];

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
      expect(tester.takeException(), isNotNull);

      for (final id in <String>[
        'm02-w1-barcode-batch-a',
        'm02-w1-barcode-batch-b',
      ]) {
        expect(
          store.catalog.products.singleWhere((product) => product.id == id).barcode,
          isEmpty,
        );
      }
      final durableRows = await database.customSelect(
        '''
        SELECT id, barcode FROM products
        WHERE id IN ('m02-w1-barcode-batch-a', 'm02-w1-barcode-batch-b')
        ''',
      ).get();
      expect(durableRows, hasLength(2));
      expect(durableRows.every((row) => row.read<String>('barcode').isEmpty),
          isTrue);
      expect((await database.customSelect(
        "SELECT value FROM settings WHERE key = 'products_v4'",
      ).getSingle()).data['value'], settingsBefore);
      expect((await database.customSelect(
        "SELECT value FROM local_key_values WHERE key = 'products_v4'",
      ).getSingle()).data['value'], mirrorBefore);
      expect(
        store.sync.changes
            .where((change) =>
                change.entityType == 'product' &&
                <String>{
                  'm02-w1-barcode-batch-a',
                  'm02-w1-barcode-batch-b',
                }.contains(change.entityId))
            .length,
        cachedEventsBefore,
      );
      expect((await database.customSelect(
        """SELECT COUNT(*) AS n FROM sync_events
           WHERE entity_type = 'product' AND entity_id IN (
             'm02-w1-barcode-batch-a', 'm02-w1-barcode-batch-b'
           )""",
      ).getSingle()).data['n'], durableEventsBefore);

      await database.customStatement(
        'DROP TRIGGER IF EXISTS w1_reject_barcode_batch_b_insert',
      );
      await database.customStatement(
        'DROP TRIGGER IF EXISTS w1_reject_barcode_batch_b_update',
      );
      await tester.tap(find.text(labels.text('generate_missing_barcodes')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(labels.text('confirm')));
      await tester.pumpAndSettle();

      final generated = <String, String>{
        for (final id in <String>[
          'm02-w1-barcode-batch-a',
          'm02-w1-barcode-batch-b',
        ])
          id: store.catalog.products
              .singleWhere((product) => product.id == id)
              .barcode,
      };
      expect(generated.values.every((barcode) => barcode.isNotEmpty), isTrue);
      expect(generated.values.toSet(), hasLength(2));
      final successfulRows = await database.customSelect(
        '''
        SELECT id, barcode FROM products
        WHERE id IN ('m02-w1-barcode-batch-a', 'm02-w1-barcode-batch-b')
        ''',
      ).get();
      expect(
        <String, String>{
          for (final row in successfulRows)
            row.read<String>('id'): row.read<String>('barcode'),
        },
        generated,
      );
      final settingsAfter = (await database.customSelect(
        "SELECT value FROM settings WHERE key = 'products_v4'",
      ).getSingle()).data['value'] as String;
      final mirrorAfter = (await database.customSelect(
        "SELECT value FROM local_key_values WHERE key = 'products_v4'",
      ).getSingle()).data['value'];
      expect(mirrorAfter, settingsAfter);
      final committedEvents = await database.customSelect(
        """SELECT id, entity_id FROM sync_events
           WHERE entity_type = 'product' AND operation = 'update'
             AND entity_id IN (
               'm02-w1-barcode-batch-a', 'm02-w1-barcode-batch-b'
             )""",
      ).get();
      expect(committedEvents, hasLength(2));
      for (final event in committedEvents) {
        final queued = await database.customSelect(
          'SELECT change_id FROM sync_queue WHERE change_id = ?',
          variables: <Variable<Object>>[
            Variable<String>(event.read<String>('id')),
          ],
        ).get();
        if (store.sync.queue.any(
          (item) => item.changeId == event.read<String>('id'),
        )) {
          expect(queued, isNotEmpty);
        } else {
          final cached = store.sync.changes.singleWhere(
            (change) => change.id == event.read<String>('id'),
          );
          expect(cached.isSynced, isTrue);
        }
      }
      expect(
        store.sync.changes
            .where((change) =>
                change.entityType == 'product' &&
                change.operation == 'update' &&
                generated.containsKey(change.entityId))
            .length,
        2,
      );

      await store.runtime.reloadAllAfterDatabaseChange();
      for (final entry in generated.entries) {
        expect(
          store.catalog.products
              .singleWhere((product) => product.id == entry.key)
              .barcode,
          entry.value,
        );
      }
    },
  );
}
