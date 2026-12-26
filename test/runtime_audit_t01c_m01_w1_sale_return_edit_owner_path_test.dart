import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/sales/sales_page.dart';
import 'package:ventio/models/sale_item.dart';
import 'package:ventio/models/sensitive_action.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Widget _salesApp(AppStore store) => MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
      home: Scaffold(body: SalesPage(store: store)),
    );

Future<Map<String, dynamic>> _persistedCreditNotes() async {
  final row = await SqliteMigrationManager.database!.customSelect(
    '''
    SELECT value FROM settings WHERE key = 'credit_notes_v1'
    UNION ALL
    SELECT value FROM local_key_values WHERE key = 'credit_notes_v1'
    LIMIT 1
    ''',
  ).getSingle();
  return <String, dynamic>{
    for (final item in jsonDecode(row.read<String>('value')) as List<dynamic>)
      (item as Map<String, dynamic>)['id'] as String: item,
  };
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'SAL-008.normal invoice history edit updates the persisted latest return',
    (tester) async {
      tester.view.physicalSize = const Size(1600, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      const productId = 'm01-w1-sal008-return-edit-product';
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: productId,
          code: 'M01-W1-SAL008-EDIT',
          name: 'M01 W1 Sale Return Edit Product',
          stock: 5,
          price: 10,
          cost: 4,
        ),
      );
      final sale = await store.commerce.createSale(
        customerId: 'm01-w1-sal008-customer',
        customerName: 'M01 W1 Sale Return Customer',
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        items: const <SaleItem>[
          SaleItem(
            productId: productId,
            productName: 'M01 W1 Sale Return Edit Product',
            quantity: 3,
            unitPrice: 10,
          ),
        ],
      );
      expect(
        await store.security.authorizeSensitiveAction(
          action: SensitiveAction.saleReverse,
          password: 'OwnerPass123',
        ),
        isTrue,
      );
      final originalReturn = await store.commerce.returnSale(
        sale.id,
        returnedQuantities: const <String, double>{productId: 1},
      );
      final persistedBefore = await _persistedCreditNotes();
      final before = persistedBefore[originalReturn.id] as Map<String, dynamic>;
      expect(before['version'], originalReturn.version);
      expect(before['amount'], 10);
      expect((before['items'] as List<dynamic>).single['quantity'], 1);

      await tester.pumpWidget(_salesApp(store));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(SalesPage)));
      await tester.tap(find.text(tr.text('recent_invoices')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.text(sale.invoiceNo).first);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final editReturn = find.ancestor(
        of: find.byIcon(Icons.edit_note_outlined),
        matching: find.byType(OutlinedButton),
      );
      expect(editReturn, findsOneWidget);
      await tester.tap(editReturn);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      final quantityField = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      );
      expect(quantityField, findsOneWidget);
      await tester.enterText(quantityField, '2');
      await tester.tap(find.byIcon(Icons.save_outlined));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      final passwordField = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      );
      expect(passwordField, findsOneWidget);
      await tester.enterText(passwordField, 'OwnerPass123');
      await tester.tap(find.widgetWithText(FilledButton, tr.text('verify')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      final persistedAfter = await _persistedCreditNotes();
      final after = persistedAfter[originalReturn.id] as Map<String, dynamic>;
      expect(after['version'], originalReturn.version + 1);
      expect(after['amount'], 20);
      expect((after['items'] as List<dynamic>).single['quantity'], 2);
      expect(after['status'], originalReturn.status);
      expect(after['operationReferenceId'], isNot(originalReturn.operationReferenceId));
      expect(tester.takeException(), isNull);
    },
  );
}
