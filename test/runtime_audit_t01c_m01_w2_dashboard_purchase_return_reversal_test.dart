import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/purchase_item.dart';
import 'package:ventio/models/sensitive_action.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M01-W2-RPT020-REVERSAL dashboard nets a linked owner purchase return from persisted rows',
    () async {
      final store = await support.readyPhase5SqliteStore();
      const productId = 'm01-w2-rpt020-return-product';
      const supplierId = 'm01-w2-rpt020-return-supplier';
      const quantity = 3.0;
      const unitCost = 11.0;
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: productId,
          code: 'M01-W2-RPT020-RETURN',
          name: 'M01 W2 dashboard return product',
          stock: 0,
          price: 16,
          cost: unitCost,
        ),
      );
      final source = await store.commerce.createPurchase(
        supplierId: supplierId,
        supplierName: 'M01 W2 dashboard return supplier',
        receiveNow: true,
        paymentStatus: 'credit',
        paymentMethod: 'Credit',
        items: const <PurchaseItem>[
          PurchaseItem(
            productId: productId,
            productName: 'M01 W2 dashboard return product',
            quantity: quantity,
            unitCost: unitCost,
          ),
        ],
      );
      final db = SqliteMigrationManager.database!;
      final beforeReturn = await BusinessSqliteStore.buildDashboardSummary(
        db,
        reference: DateTime(2026, 6, 10, 12),
      );
      expect((beforeReturn['totalPurchasesAmount'] as num).toDouble(), 33);

      expect(
        await store.security.authorizeSensitiveAction(
          action: SensitiveAction.purchaseReverse,
          password: 'OwnerPass123',
        ),
        isTrue,
      );
      final sourceLine = source.items.single;
      final returned = await store.commerce.createPurchaseReturn(
        sourcePurchaseId: source.id,
        items: <PurchaseItem>[
          PurchaseItem(
            sourceLineId: sourceLine.lineId,
            productId: sourceLine.productId,
            productName: sourceLine.productName,
            quantity: quantity,
            unitCost: unitCost,
          ),
        ],
        reason: 'M01 dashboard reversal witness',
      );

      final persisted = await db.customSelect(
        '''
        SELECT p.id, p.document_type, p.source_purchase_id, p.deleted_at,
               SUM(pi.quantity * pi.unit_cost) AS line_amount,
               SUM(pi.quantity) AS line_quantity,
               MAX(pi.unit_cost) AS line_unit_cost,
               COUNT(pi.id) AS line_count
        FROM purchases p
        LEFT JOIN purchase_items pi ON pi.purchase_id = p.id
        WHERE p.id IN (?, ?)
        GROUP BY p.id, p.document_type, p.source_purchase_id, p.deleted_at
        ORDER BY p.id
        ''',
        variables: <Variable<Object>>[
          Variable<String>(source.id),
          Variable<String>(returned.id),
        ],
      ).get();
      expect(persisted, hasLength(2));
      final sourceRow = persisted.singleWhere(
        (row) => row.read<String>('id') == source.id,
      );
      final returnRow = persisted.singleWhere(
        (row) => row.read<String>('id') == returned.id,
      );
      expect(sourceRow.read<String>('document_type'), 'purchase');
      expect(sourceRow.read<String>('source_purchase_id'), '');
      expect(sourceRow.read<String>('deleted_at'), '');
      expect(sourceRow.read<int>('line_count'), 1);
      expect((sourceRow.read<num>('line_quantity')).toDouble(), quantity);
      expect((sourceRow.read<num>('line_unit_cost')).toDouble(), unitCost);
      expect((sourceRow.read<num>('line_amount')).toDouble(), 33);
      expect(returnRow.read<String>('document_type'), 'purchase_return');
      expect(returnRow.read<String>('source_purchase_id'), source.id);
      expect(returnRow.read<String>('deleted_at'), '');
      expect(returnRow.read<int>('line_count'), 1);
      expect((returnRow.read<num>('line_quantity')).toDouble(), quantity);
      expect((returnRow.read<num>('line_unit_cost')).toDouble(), unitCost);
      expect((returnRow.read<num>('line_amount')).toDouble(), 33);

      // Compute the expected total from the persisted source documents without
      // using the dashboard aggregation query: original cost minus linked
      // return cost is zero, so the visible dashboard must consume the reversal.
      final expectedNet =
          (sourceRow.read<num>('line_amount')).toDouble() -
              (returnRow.read<num>('line_amount')).toDouble();
      expect(expectedNet, 0);
      final afterReturn = await BusinessSqliteStore.buildDashboardSummary(
        db,
        reference: DateTime(2026, 6, 10, 12),
      );
      expect(
        (afterReturn['totalPurchasesAmount'] as num).toDouble(),
        expectedNet,
      );
    },
  );
}
