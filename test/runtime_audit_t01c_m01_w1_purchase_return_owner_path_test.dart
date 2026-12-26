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
    'PUR-010.normal Purchases owner route creates a linked return document',
    (tester) async {
      tester.view.physicalSize = const Size(1600, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      const productId = 'm01-w1-pur010-return-product';
      const supplierId = 'm01-w1-pur010-return-supplier';
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: productId,
          code: 'M01-W1-PUR010-RETURN',
          name: 'M01 W1 Purchase Return Product',
          stock: 0,
          price: 12,
          cost: 4,
        ),
      );
      final source = await store.commerce.createPurchase(
        supplierId: supplierId,
        supplierName: 'M01 W1 Purchase Return Supplier',
        items: const <PurchaseItem>[
          PurchaseItem(
            productId: productId,
            productName: 'M01 W1 Purchase Return Product',
            quantity: 5,
            unitCost: 4,
          ),
        ],
        receiveNow: true,
        paymentStatus: 'credit',
        paymentMethod: 'Credit',
      );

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
      expect(sourcePicker, findsOneWidget);
      await tester.tap(sourcePicker);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.textContaining(source.purchaseNo).last);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      final quantityField =
          find.widgetWithText(TextField, tr.text('return_quantity'));
      expect(quantityField, findsOneWidget);
      await tester.enterText(quantityField, '2');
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

      final database = SqliteMigrationManager.database!;
      final returnHeader = await database.customSelect(
        '''
        SELECT id, status, document_type, source_purchase_id, subtotal
        FROM purchases
        WHERE document_type = 'purchase_return' AND source_purchase_id = ?
          AND deleted_at = ''
        ''',
        variables: <Variable<Object>>[Variable<String>(source.id)],
      ).getSingle();
      final returnLine = await database.customSelect(
        '''
        SELECT source_line_id, quantity, unit_cost
        FROM purchase_items WHERE purchase_id = ? AND deleted_at = ''
        ''',
        variables: <Variable<Object>>[
          Variable<String>(returnHeader.read<String>('id')),
        ],
      ).getSingle();
      final activeMovement = await database.customSelect(
        '''
        SELECT quantity, movement_type, reference_id
        FROM stock_movements
        WHERE reference_id = ? AND movement_type = 'purchase_return'
          AND deleted_at = ''
        ''',
        variables: <Variable<Object>>[
          Variable<String>(returnHeader.read<String>('id')),
        ],
      ).getSingle();

      expect(returnHeader.read<String>('status'), 'Received');
      expect(returnHeader.read<String>('document_type'), 'purchase_return');
      expect(returnHeader.read<String>('source_purchase_id'), source.id);
      expect(returnHeader.read<double>('subtotal'), 8);
      final sourceLineId = source.items.single.lineId.trim().isEmpty
          ? '${source.id}:line:0'
          : source.items.single.lineId;
      expect(returnLine.read<String>('source_line_id'), sourceLineId);
      expect(returnLine.read<double>('quantity'), 2);
      expect(returnLine.read<double>('unit_cost'), 4);
      expect(activeMovement.read<double>('quantity'), -2);
      expect(
        activeMovement.read<String>('reference_id'),
        returnHeader.read<String>('id'),
      );
      expect(tester.takeException(), isNull);
    },
  );
}
