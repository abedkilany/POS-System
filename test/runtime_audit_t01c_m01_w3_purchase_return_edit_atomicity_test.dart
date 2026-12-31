import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/models/purchase_item.dart';
import 'package:ventio/models/sensitive_action.dart';
import 'package:ventio/models/supplier.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'AUD-T01C-M01-W3-PUR008-FA purchase return edit rolls back when rebuilt receipt insert fails',
    () async {
      final store = await support.readyPhase5SqliteStore();
      addTearDown(support.shutdownPhase5SqliteStoreForTesting);
      final database = SqliteMigrationManager.database!;
      const productId = 'm01-w3-return-atomic-product';
      const supplierId = 'm01-w3-return-atomic-supplier';
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: productId,
          code: 'M01-W3-RET-ATOMIC',
          stock: 0,
          cost: 6,
        ),
      );
      await store.commerce.addOrUpdateSupplier(
        const Supplier(
          id: supplierId,
          name: 'M01 W3 return atomic supplier',
          phone: '',
          address: '',
          notes: '',
        ),
      );
      final source = await store.commerce.createPurchase(
        supplierId: supplierId,
        supplierName: 'M01 W3 return atomic supplier',
        items: const <PurchaseItem>[
          PurchaseItem(
            productId: productId,
            productName: 'M01 W3 return atomic product',
            quantity: 5,
            unitCost: 6,
          ),
        ],
        receiveNow: true,
        paymentStatus: 'credit',
        paymentMethod: 'Credit',
      );
      expect(
        await store.security.authorizeSensitiveAction(
          action: SensitiveAction.purchaseReverse,
          password: 'OwnerPass123',
        ),
        isTrue,
      );
      final sourceLine = source.items.single;
      final initialReturn = await store.commerce.createPurchaseReturn(
        sourcePurchaseId: source.id,
        items: <PurchaseItem>[
          PurchaseItem(
            sourceLineId: sourceLine.lineId,
            productId: productId,
            productName: sourceLine.productName,
            quantity: 2,
            unitCost: sourceLine.unitCost,
          ),
        ],
        reason: 'M01 W3 return edit atomicity fixture',
      );
      expect(await store.inventory.totalStockFromSqlite(productId), 3);

      expect(
        await store.security.authorizeSensitiveAction(
          action: SensitiveAction.purchaseReverse,
          password: 'OwnerPass123',
        ),
        isTrue,
      );
      await database.customStatement('''
        CREATE TRIGGER m01_w3_reject_return_edit_rebuilt_receipt
        BEFORE INSERT ON stock_movements
        WHEN NEW.movement_type = 'purchase_receive'
          AND NEW.reason = 'Purchase return edited - rebuilt receipt'
        BEGIN
          SELECT RAISE(ABORT, 'M01 W3 injected purchase return rebuild failure');
        END
      ''');

      await expectLater(
        store.commerce.editPurchaseReturn(
          purchaseId: initialReturn.id,
          expectedVersion: initialReturn.version,
          supplierId: supplierId,
          supplierName: 'M01 W3 return atomic supplier',
          items: <PurchaseItem>[
            PurchaseItem(
              lineId: initialReturn.items.single.lineId,
              sourceLineId: sourceLine.lineId,
              productId: productId,
              productName: sourceLine.productName,
              quantity: 3,
              unitCost: sourceLine.unitCost,
            ),
          ],
        ),
        throwsA(
          predicate<Object>(
            (error) => error.toString().contains(
              'M01 W3 injected purchase return rebuild failure',
            ),
          ),
        ),
      );

      final persistedReturn = await database.customSelect(
        'SELECT status, version FROM purchases WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(initialReturn.id)],
      ).getSingle();
      final persistedLine = await database.customSelect(
        'SELECT quantity, unit_cost FROM purchase_items WHERE purchase_id = ?',
        variables: <Variable<Object>>[Variable<String>(initialReturn.id)],
      ).getSingle();
      final editEvents = await database.customSelect(
        "SELECT COUNT(*) AS n FROM sync_events "
        "WHERE entity_type = 'purchase' AND entity_id = ? AND operation = 'edit_return'",
        variables: <Variable<Object>>[Variable<String>(initialReturn.id)],
      ).getSingle();

      expect(persistedReturn.read<String>('status'), 'Returned');
      expect(persistedReturn.read<int>('version'), initialReturn.version);
      expect(persistedLine.read<double>('quantity'), 2);
      expect(persistedLine.read<double>('unit_cost'), 6);
      expect(await store.inventory.totalStockFromSqlite(productId), 3);
      expect(editEvents.read<int>('n'), 0);
    },
  );
}
