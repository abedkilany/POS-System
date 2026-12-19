import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/models/purchase_item.dart';
import 'package:ventio/models/sale_item.dart';
import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  test(
    'sale returns can be cancelled newest-first exactly once with stock and journal reversal',
    () async {
      final store = await support.readyPhase5SqliteStore();
      addTearDown(support.shutdownPhase5SqliteStoreForTesting);
      const productId = 'sale-return-cancel-item';

      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: productId,
          code: 'RETURN-CANCEL-ITEM',
          name: 'Return cancellation item',
          stock: 0,
          cost: 2,
        ),
      );
      await store.commerce.createPurchase(
        supplierId: 'supplier-return-cancel',
        supplierName: 'Return cancellation supplier',
        receiveNow: true,
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        items: const [
          PurchaseItem(
            productId: productId,
            productName: 'Return cancellation item',
            quantity: 5,
            unitCost: 2,
          ),
        ],
      );
      final sale = await store.commerce.createSale(
        customerId: 'customer-return-cancel',
        customerName: 'Return cancellation customer',
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        items: const [
          SaleItem(
            productId: productId,
            productName: 'Return cancellation item',
            unitPrice: 5,
            quantity: 3,
          ),
        ],
      );

      final first = await store.commerce.returnSale(
        sale.id,
        returnedQuantities: const {productId: 1},
      );
      await Future<void>.delayed(const Duration(milliseconds: 2));
      final second = await store.commerce.returnSale(
        sale.id,
        returnedQuantities: const {productId: 1},
      );
      final db = SqliteMigrationManager.database!;
      Future<double> quantity() => support.sqliteWarehouseQuantity(
            productId: productId,
            warehouseId: sale.warehouseId,
            storeId: store.runtime.identity.storeId,
          );

      expect(await quantity(), 4);

      await expectLater(
        store.commerce.cancelSaleReturn(
          creditNoteId: first.id,
          expectedVersion: first.version,
        ),
        throwsA(isA<StateError>()),
      );
      expect(await quantity(), 4);

      final cancelledSecond = await store.commerce.cancelSaleReturn(
        creditNoteId: second.id,
        expectedVersion: second.version,
      );
      expect(cancelledSecond.status.toLowerCase(), 'cancelled');
      expect(await quantity(), 3);

      await expectLater(
        store.commerce.cancelSaleReturn(
          creditNoteId: second.id,
          expectedVersion: cancelledSecond.version,
        ),
        throwsA(isA<StateError>()),
      );
      expect(await quantity(), 3);

      final cancelledFirst = await store.commerce.cancelSaleReturn(
        creditNoteId: first.id,
        expectedVersion: first.version,
      );
      expect(cancelledFirst.status.toLowerCase(), 'cancelled');
      expect(await quantity(), 2);

      final reversalCount = await db.customSelect(
        '''
        SELECT COUNT(*) AS c
        FROM journal_entries reversal
        WHERE reversal.status = 'posted' AND reversal.deleted_at = ''
          AND reversal.reversed_entry_id IN (
            SELECT original.id
            FROM journal_entries original
            WHERE original.reference_type = 'sale_return'
              AND original.reference_id IN (?, ?)
              AND original.status IN ('reversed', 'void', 'posted')
              AND original.deleted_at = ''
          )
        ''',
        variables: [
          Variable<String>(first.id),
          Variable<String>(second.id),
        ],
      ).getSingle();
      expect(reversalCount.read<int>('c'), 2);
    },
  );
}
