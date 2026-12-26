import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/purchases/purchases_page.dart';
import 'package:ventio/models/purchase_item.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Widget _purchasesApp(AppStore store) => MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
      home: Scaffold(body: PurchasesPage(store: store)),
    );

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'PUR-010.invalid_boundary owner dialog rejects return beyond received quantity',
    (tester) async {
      tester.view.physicalSize = const Size(1600, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      const productId = 'm01-w1-pur010-overreturn-product';
      const supplierId = 'm01-w1-pur010-overreturn-supplier';
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: productId,
          code: 'M01-W1-PUR010-OVERRETURN',
          name: 'M01 W1 Over Return Product',
          stock: 0,
          price: 12,
          cost: 4,
        ),
      );
      final source = await store.commerce.createPurchase(
        supplierId: supplierId,
        supplierName: 'M01 W1 Over Return Supplier',
        items: const <PurchaseItem>[
          PurchaseItem(
            productId: productId,
            productName: 'M01 W1 Over Return Product',
            quantity: 5,
            unitCost: 4,
          ),
        ],
        receiveNow: true,
        paymentStatus: 'credit',
        paymentMethod: 'Credit',
      );
      final database = SqliteMigrationManager.database!;
      final sourceBefore = await database.customSelect(
        'SELECT status, subtotal, version FROM purchases WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(source.id)],
      ).getSingle();
      final sourceLineBefore = await database.customSelect(
        'SELECT quantity, unit_cost FROM purchase_items WHERE purchase_id = ?',
        variables: <Variable<Object>>[Variable<String>(source.id)],
      ).getSingle();
      expect(sourceBefore.read<String>('status'), 'Received');
      expect(sourceLineBefore.read<double>('quantity'), 5);

      await tester.pumpWidget(_purchasesApp(store));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(PurchasesPage)));
      await tester.tap(find.widgetWithText(
        OutlinedButton,
        tr.text('new_purchase_return'),
      ));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final sourcePicker = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(DropdownButtonFormField),
      );
      await tester.tap(sourcePicker);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.textContaining(source.purchaseNo).last);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      final quantityField =
          find.widgetWithText(TextField, tr.text('return_quantity'));
      expect(quantityField, findsOneWidget);
      await tester.enterText(quantityField, '6');
      await tester.tap(find.widgetWithText(FilledButton, tr.text('confirm')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final passwordField = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      );
      expect(passwordField, findsOneWidget);
      await tester.enterText(passwordField, 'OwnerPass123');
      await tester.tap(find.widgetWithText(FilledButton, tr.text('verify')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      expect(find.textContaining('You cannot return 6.0'), findsOneWidget);
      final sourceAfter = await database.customSelect(
        'SELECT status, subtotal, version FROM purchases WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(source.id)],
      ).getSingle();
      final sourceLineAfter = await database.customSelect(
        'SELECT quantity, unit_cost FROM purchase_items WHERE purchase_id = ?',
        variables: <Variable<Object>>[Variable<String>(source.id)],
      ).getSingle();
      final returnCount = await database.customSelect(
        '''
        SELECT COUNT(*) AS row_count FROM purchases
        WHERE source_purchase_id = ? AND document_type = 'purchase_return'
          AND deleted_at = ''
        ''',
        variables: <Variable<Object>>[Variable<String>(source.id)],
      ).getSingle();
      final returnMovementCount = await database.customSelect(
        '''
        SELECT COUNT(*) AS row_count FROM stock_movements
        WHERE product_id = ? AND movement_type = 'purchase_return'
          AND deleted_at = ''
        ''',
        variables: <Variable<Object>>[Variable<String>(productId)],
      ).getSingle();

      expect(
        sourceAfter.read<String>('status'),
        sourceBefore.read<String>('status'),
      );
      expect(
        sourceAfter.read<double>('subtotal'),
        sourceBefore.read<double>('subtotal'),
      );
      expect(
        sourceAfter.read<int>('version'),
        sourceBefore.read<int>('version'),
      );
      expect(sourceLineAfter.read<double>('quantity'), 5);
      expect(sourceLineAfter.read<double>('unit_cost'), 4);
      expect(returnCount.read<int>('row_count'), 0);
      expect(returnMovementCount.read<int>('row_count'), 0);
      expect(await store.inventory.totalStockFromSqlite(productId), 5);
      expect(tester.takeException(), isNull);
    },
  );
}
