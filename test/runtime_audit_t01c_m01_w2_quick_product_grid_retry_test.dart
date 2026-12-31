import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/sales/sales_page.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'AUD-T01C-M01-W2-SAL014-RETRY_IDEMPOTENCY replaying the same saved quick grid keeps one exact durable preference',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      const productId = 'm01-w2-quick-grid-replay-product';
      const productName = 'M01 W2 Quick Grid Product';
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: productId,
          code: 'M01-W2-QUICK-GRID-REPLAY',
          name: productName,
          stock: 7,
          price: 19,
          cost: 8,
        ),
      );

      await tester.pumpWidget(MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const [Locale('en'), Locale('ar')],
        home: SalesPage(store: store),
      ));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(SalesPage)));

      Future<String> persistedGrid() async {
        final rows = await SqliteMigrationManager.database!.customSelect(
          '''
          SELECT key, value FROM local_key_values
          WHERE key = 'sale_quick_product_pages_v1'
          UNION ALL
          SELECT key, value FROM settings
          WHERE key = 'sale_quick_product_pages_v1'
          ''',
        ).get();
        expect(rows, hasLength(1));
        expect(rows.single.read<String>('key'), 'sale_quick_product_pages_v1');
        return rows.single.read<String>('value');
      }

      await tester.tap(find.text(tr.text('edit_layout')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(productName).first);
      await tester.pumpAndSettle();
      final shortName = find.byType(TextField).last;
      await tester.enterText(shortName, 'Replay label');
      await tester.tap(find.widgetWithText(FilledButton, tr.text('save')).last);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, tr.text('save')).last);
      await tester.pumpAndSettle();

      final firstSavedState = await persistedGrid();
      expect(firstSavedState, contains(productId));
      expect(firstSavedState, contains('Replay label'));

      // Re-submit the same editor state. This preference uses replacement
      // semantics keyed by its stable storage key; there are no journal,
      // inventory, audit, or sync effects at this operation boundary.
      await tester.tap(find.text(tr.text('edit_layout')));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, tr.text('save')).last);
      await tester.pumpAndSettle();

      expect(await persistedGrid(), firstSavedState);
    },
  );
}
