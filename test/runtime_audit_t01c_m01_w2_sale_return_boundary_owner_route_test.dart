import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/features/sales/sales_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/purchase_item.dart';
import 'package:ventio/models/sale.dart';
import 'package:ventio/models/sale_item.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'AUD-T01C-M01-W2-SAL007-INVALID-BOUNDARY owner rejects return quantity above remaining sold quantity',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      const productId = 'm01-w2-sale-return-boundary-product';
      const productName = 'M01 W2 sale return boundary product';
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: productId,
          code: 'M01-W2-SALE-RETURN-BOUNDARY',
          name: productName,
          stock: 0,
          price: 10,
          cost: 4,
        ),
      );
      await store.commerce.createPurchase(
        supplierId: 'm01-w2-sale-return-boundary-supplier',
        supplierName: 'M01 W2 sale return boundary supplier',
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
        customerName: 'M01 W2 sale return boundary customer',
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
      const actorId = 'm01-w2-sale-return-boundary-manager';
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: actorId,
          fullName: 'M01 W2 sale return boundary manager',
          username: actorId,
          roleId: 'm01-w2-sale-return-boundary-manager-role',
          passwordHash: '',
        ),
        currentRole: 'M01 W2 sale return boundary manager',
        permissions: const <AppPermission>{
          AppPermission.salesView,
          AppPermission.salesCancel,
        },
        rememberLogin: false,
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
      await tester.tap(find.text(tr.text('new_sales_return')));
      await tester.pumpAndSettle();
      final sourceSelector = find.byType(DropdownButtonFormField<Sale>);
      expect(sourceSelector, findsOneWidget);
      await tester.tap(sourceSelector);
      await tester.pumpAndSettle();
      await tester.tap(find.text(sale.invoiceNo).last);
      await tester.pumpAndSettle();

      final quantityInput = find.byType(TextField);
      expect(quantityInput, findsOneWidget);
      await tester.enterText(quantityInput, '3');
      await tester.tap(find.widgetWithText(FilledButton, tr.text('confirm')));
      await tester.pumpAndSettle();

      expect(find.text(tr.text('select_return_items')), findsOneWidget);
      final persistedNotes = await SqliteMigrationManager.database!.customSelect(
        '''
        SELECT value FROM settings WHERE key = 'credit_notes_v1'
        UNION ALL
        SELECT value FROM local_key_values WHERE key = 'credit_notes_v1'
        LIMIT 1
        ''',
      ).get();
      expect(
        persistedNotes.every(
          (row) => !row.read<String>('value').contains(sale.id),
        ),
        isTrue,
      );
      final stock = await store.inventory.totalStockFromSqlite(productId);
      expect(stock, 3);
      final returnJournals = await SqliteMigrationManager.database!.customSelect(
        '''
        SELECT id FROM journal_entries
        WHERE reference_type = 'sale_return' AND deleted_at = ''
        ''',
      ).get();
      expect(returnJournals, isEmpty);
    },
  );
}
