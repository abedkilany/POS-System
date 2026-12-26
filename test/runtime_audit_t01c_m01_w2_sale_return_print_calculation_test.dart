import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/models/purchase_item.dart';
import 'package:ventio/models/sale_item.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  // AUD-T01C-M01-W2-SAL020-CALC-SOURCE
  test(
    'owner sale return line and total reconcile to persisted sale quantity and price',
    () async {
      final store = await support.readyPhase5SqliteStore();
      final database = SqliteMigrationManager.database!;
      const productId = 'm01-w2-sal020-source-product';
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: productId,
          code: 'M01-W2-SAL020-SOURCE',
          stock: 0,
          price: 7,
          cost: 3,
        ),
      );
      await store.commerce.createPurchase(
        supplierId: 'm01-w2-sal020-source-supplier',
        supplierName: 'M01 W2 SAL020 supplier',
        receiveNow: true,
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        items: const <PurchaseItem>[
          PurchaseItem(
            productId: productId,
            productName: 'M01 W2 SAL020 product',
            quantity: 5,
            unitCost: 3,
          ),
        ],
      );
      final sale = await store.commerce.createSale(
        customerId: 'm01-w2-sal020-customer',
        customerName: 'M01 W2 SAL020 customer',
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        items: const <SaleItem>[
          SaleItem(
            productId: productId,
            productName: 'M01 W2 SAL020 product',
            quantity: 3,
            unitPrice: 7,
          ),
        ],
      );

      final persistedSale = await database.customSelect(
        '''
        SELECT s.total, si.quantity, si.unit_price
        FROM sales s
        JOIN sale_items si ON si.sale_id = s.id
        WHERE s.id = ? AND s.deleted_at = ''
          AND si.product_id = ?
        ''',
        variables: <Variable<Object>>[
          Variable<String>(sale.id),
          Variable<String>(productId),
        ],
      ).getSingle();
      final persistedQuantity =
          persistedSale.read<num>('quantity').toDouble();
      final persistedUnitPrice =
          persistedSale.read<num>('unit_price').toDouble();
      expect(persistedSale.read<num>('total').toDouble(), 21);
      expect(persistedQuantity, 3);
      expect(persistedUnitPrice, 7);

      final returnedQuantity = 2.0;
      final expectedReturnedAmount = returnedQuantity * persistedUnitPrice;
      final note = await store.commerce.returnSale(
        sale.id,
        returnedQuantities: <String, double>{productId: returnedQuantity},
      );

      // Credit notes are persisted as the settings JSON key; read that
      // durable payload directly rather than relying only on the returned
      // in-memory CreditNote object.
      final persistedCreditNotesRow = await database.customSelect(
        "SELECT value FROM settings WHERE key = 'credit_notes_v1'",
      ).getSingle();
      final persistedCreditNotes = jsonDecode(
        persistedCreditNotesRow.read<String>('value'),
      ) as List<dynamic>;
      final persistedCreditNote = persistedCreditNotes
          .map((item) => Map<String, dynamic>.from(item as Map))
          .singleWhere((item) => item['id'] == note.id);
      final persistedNoteItems = persistedCreditNote['items'] as List<dynamic>;
      final persistedNoteItem =
          Map<String, dynamic>.from(persistedNoteItems.single as Map);

      expect(note.items, hasLength(1));
      expect(note.items.single.productId, productId);
      expect(note.items.single.quantity, returnedQuantity);
      expect(note.items.single.unitPrice, persistedUnitPrice);
      expect(note.items.single.lineTotal, expectedReturnedAmount);
      expect(note.amount, expectedReturnedAmount);
      expect(
        (persistedNoteItem['quantity'] as num).toDouble(),
        returnedQuantity,
      );
      expect(
        (persistedNoteItem['unitPrice'] as num).toDouble(),
        persistedUnitPrice,
      );
      expect(
        (persistedNoteItem['quantity'] as num).toDouble() *
            (persistedNoteItem['unitPrice'] as num).toDouble(),
        expectedReturnedAmount,
      );
      expect((persistedCreditNote['amount'] as num).toDouble(),
          expectedReturnedAmount);
    },
  );
}
