import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/barcode/barcode_labels_page.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'AUD-T01C-R12-A02-W2-BAR003-FA-01 failed later barcode write restores prior and failed rows',
    (tester) async {
      final store = await support.readyPhase5SqliteStore();
      final db = SqliteMigrationManager.database!;
      final first = support.phase5Product(
        id: 'r12-barcode-first',
        code: 'R12-BAR-FIRST',
        stock: 0,
      );
      final second = support.phase5Product(
        id: 'r12-barcode-second',
        code: 'R12-BAR-SECOND',
        stock: 0,
      );
      await store.catalog.addOrUpdateProduct(first);
      await store.catalog.addOrUpdateProduct(second);

      await db.customStatement('''
        CREATE TEMP TRIGGER r12_barcode_second_write_failure
        BEFORE UPDATE OF barcode ON products
        WHEN OLD.id = '${second.id}' AND NEW.barcode <> ''
        BEGIN SELECT RAISE(ABORT, 'R12 injected second barcode write failure'); END
        ''');

      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: const <Locale>[Locale('en')],
          home: Scaffold(body: BarcodeLabelsPage(store: store)),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Generate Missing Automatically'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Confirm'));
      await tester.pumpAndSettle();
      final error = tester.takeException();
      expect(
        error.toString(),
        contains('R12 injected second barcode write failure'),
      );

      expect(store.catalog.productById(first.id)?.barcode, isEmpty);
      expect(store.catalog.productById(second.id)?.barcode, isEmpty);

      final durable = await db.customSelect(
        'SELECT id, barcode FROM products WHERE id IN (?, ?) ORDER BY id',
        variables: <Variable<Object>>[
          Variable<String>(first.id),
          Variable<String>(second.id),
        ],
      ).get();
      expect(durable, hasLength(2));
      expect(
        durable.map((row) => row.read<String>('barcode')),
        everyElement(isEmpty),
      );

      final queued = await db.customSelect(
        '''
        SELECT e.payload_json
        FROM pending_sync_changes p
        JOIN sync_events e ON e.id = p.event_id
        WHERE e.entity_type = 'product' AND e.entity_id IN (?, ?)
        ''',
        variables: <Variable<Object>>[
          Variable<String>(first.id),
          Variable<String>(second.id),
        ],
      ).get();
      expect(queued, hasLength(2));
      expect(
        queued.map(
          (row) =>
              (jsonDecode(row.read<String>('payload_json'))
                  as Map<String, dynamic>)['barcode'],
        ),
        everyElement(isEmpty),
      );

      await db.customStatement('DROP TRIGGER r12_barcode_second_write_failure');
    },
  );
}
