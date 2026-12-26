import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/sales/delivery_notes_page.dart';
import 'package:ventio/models/purchase_item.dart';
import 'package:ventio/models/sale_item.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Future<AppStore> _reopenStore() async {
  await support.shutdownPhase5SqliteStoreForTesting();
  final status =
      await SqliteMigrationManager.initializeFromExistingSqliteIfValidated();
  if (!status.sqliteFoundationReady || SqliteMigrationManager.database == null) {
    throw StateError('Delivery note SQLite state did not reopen.');
  }
  await LocalDatabaseService.useSqliteDatabaseForTesting(
    SqliteMigrationManager.database!,
  );
  await LocalDatabaseService.initialize();
  final store = AppStore();
  await store.runtime.initialize();
  await store.runtime.ensureHeavyDataLoaded(failOnError: true);
  return store;
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'AUD-T01C-M01-W2-DLV001-RESTART owner creates a draft delivery note that survives SQLite reopen',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      const productId = 'm01-w2-delivery-note-restart-product';
      const productName = 'M01 W2 delivery note restart product';
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: productId,
          code: 'M01-W2-DLV001-RESTART',
          name: productName,
          stock: 0,
          price: 10,
          cost: 4,
        ),
      );
      await store.commerce.createPurchase(
        supplierId: 'm01-w2-delivery-note-restart-supplier',
        supplierName: 'M01 W2 delivery note restart supplier',
        receiveNow: true,
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        items: const <PurchaseItem>[
          PurchaseItem(
            productId: productId,
            productName: productName,
            quantity: 5,
            unitCost: 4,
          ),
        ],
      );
      final sale = await store.commerce.createSale(
        customerName: 'M01 W2 delivery note restart customer',
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        items: const <SaleItem>[
          SaleItem(
            productId: productId,
            productName: productName,
            quantity: 2,
            unitPrice: 10,
          ),
        ],
      );
      final stockBefore = await store.inventory.totalStockFromSqlite(productId);
      expect(stockBefore, 3);

      await tester.pumpWidget(MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const [Locale('en'), Locale('ar')],
        home: DeliveryNotesPage(store: store),
      ));
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(
        tester.element(find.byType(DeliveryNotesPage)),
      );
      await tester.tap(find.byTooltip(tr.text('create_delivery_note')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(sale.invoiceNo).last);
      await tester.pumpAndSettle();

      final created = store.commerce.deliveryNotes.single;
      expect(created.saleId, sale.id);
      expect(created.invoiceNo, sale.invoiceNo);
      expect(created.status, 'Draft');
      expect(created.items.single.productId, productId);
      expect(created.items.single.quantity, 2);
      final db = SqliteMigrationManager.database!;
      final durableItem = await db.customSelect(
        'SELECT product_id, quantity FROM delivery_note_items WHERE delivery_note_id = ?',
        variables: <Variable<Object>>[Variable<String>(created.id)],
      ).getSingle();
      expect(durableItem.read<String>('product_id'), productId);
      expect(durableItem.read<double>('quantity'), 2);

      await tester.pumpWidget(const SizedBox.shrink());
      final reopened = await _reopenStore();
      addTearDown(() async {
        await reopened.runtime.prepareForShutdown();
        reopened.dispose();
      });
      await reopened.commerce.ensureDeliveryNotesLoaded();
      final recovered = reopened.commerce.deliveryNotes.single;
      expect(recovered.id, created.id);
      expect(recovered.saleId, sale.id);
      expect(recovered.invoiceNo, sale.invoiceNo);
      expect(recovered.status, 'Draft');
      expect(recovered.items.single.productId, productId);
      expect(recovered.items.single.quantity, 2);
      expect(await reopened.inventory.totalStockFromSqlite(productId), stockBefore);
    },
  );
}
