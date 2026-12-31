import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/purchase_item.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  late AppStore store;

  setUp(() async {
    store = await support.readyPhase5SqliteStore();
  });

  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'received purchase cancellation traces its durable stock and accounting reversals',
    () async {
      const productId = 'm01-w1-purchase-cancel-product';
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: productId,
          code: 'M01-W1-PUR-CANCEL',
          name: 'M01 W1 purchase cancel item',
          stock: 0,
          price: 10,
          cost: 4,
        ),
      );
      final purchase = await store.commerce.createPurchase(
        supplierId: 'm01-w1-purchase-cancel-supplier',
        supplierName: 'M01 W1 purchase cancel supplier',
        receiveNow: true,
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        items: const <PurchaseItem>[
          PurchaseItem(
            productId: productId,
            productName: 'M01 W1 purchase cancel item',
            quantity: 5,
            unitCost: 4,
          ),
        ],
      );
      expect(await store.inventory.totalStockFromSqlite(productId), 5);
      await store.commerce.cancelPurchase(purchase.id, reason: 'M01 W1 audit');
      expect(await store.inventory.totalStockFromSqlite(productId), 0);

      final db = SqliteMigrationManager.database!;
      final cancelled = await db.customSelect(
        'SELECT status, reversal_applied FROM purchases WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(purchase.id)],
      ).getSingle();
      expect(cancelled.read<String>('status'), 'Cancelled');
      expect(cancelled.read<int>('reversal_applied'), 1);
      final movementRows = await db.customSelect(
        'SELECT id, movement_type, quantity, source_movement_id, '
        'reversal_of_movement_id FROM stock_movements '
        'WHERE reference_id = ? AND deleted_at = \'\' ORDER BY movement_type',
        variables: <Variable<Object>>[Variable<String>(purchase.id)],
      ).get();
      expect(movementRows, hasLength(2));
      final receive = movementRows.singleWhere(
          (row) => row.read<double>('quantity') > 0);
      final reversal = movementRows.singleWhere(
          (row) => row.read<double>('quantity') < 0);
      expect(receive.read<double>('quantity'), 5);
      expect(reversal.read<double>('quantity'), -5);
      expect(reversal.read<String>('source_movement_id'),
          receive.read<String>('id'));
      expect(reversal.read<String>('reversal_of_movement_id'),
          receive.read<String>('id'));

      final journals = await db.customSelect(
        'SELECT je.id, je.reference_type, je.reversed_entry_id, '
        'jl.account_id, jl.debit, jl.credit '
        'FROM journal_entries je JOIN journal_lines jl ON jl.entry_id = je.id '
        "WHERE je.deleted_at = '' AND je.status IN ('posted', 'reversed') "
        "AND (je.reference_type = 'purchase' AND je.reference_id = ? "
        'OR je.reversed_entry_id IN (SELECT id FROM journal_entries '
        "WHERE reference_type = 'purchase' AND reference_id = ?))",
        variables: <Variable<Object>>[
          Variable<String>(purchase.id),
          Variable<String>(purchase.id),
        ],
      ).get();
      expect(journals, isNotEmpty);
      final netByAccount = <String, double>{};
      for (final row in journals) {
        final accountId = row.read<String>('account_id');
        netByAccount[accountId] = (netByAccount[accountId] ?? 0) +
            row.read<double>('debit') - row.read<double>('credit');
      }
      expect(netByAccount.values.every((value) => value.abs() < 0.000001),
          isTrue);
      final supplierCancellation = await db.customSelect(
        "SELECT account_type, account_id, type, debit, credit "
        "FROM account_transactions WHERE reference_id = ? "
        "AND type = 'cancel' AND deleted_at = ''",
        variables: <Variable<Object>>[Variable<String>(purchase.id)],
      ).get();
      expect(supplierCancellation, hasLength(1));
      expect(supplierCancellation.single.read<String>('account_type'), 'supplier');
      expect(supplierCancellation.single.read<String>('account_id'),
          'm01-w1-purchase-cancel-supplier');
      expect(supplierCancellation.single.read<double>('debit'), 20);
      expect(supplierCancellation.single.read<double>('credit'), 0);
    },
  );

  test(
    'failed purchase cancellation leaves durable effects and stock unchanged',
    () async {
      const productId = 'm01-w1-purchase-cancel-failure-product';
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: productId,
          code: 'M01-W1-PUR-CANCEL-FAIL',
          name: 'M01 W1 purchase cancel failure item',
          stock: 0,
          price: 10,
          cost: 4,
        ),
      );
      final purchase = await store.commerce.createPurchase(
        supplierId: 'm01-w1-purchase-cancel-failure-supplier',
        supplierName: 'M01 W1 purchase cancel failure supplier',
        receiveNow: true,
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        items: const <PurchaseItem>[
          PurchaseItem(
            productId: productId,
            productName: 'M01 W1 purchase cancel failure item',
            quantity: 5,
            unitCost: 4,
          ),
        ],
      );
      final db = SqliteMigrationManager.database!;
      Future<Map<String, List<Map<String, Object?>>>> snapshot() async {
        final result = <String, List<Map<String, Object?>>>{};
        for (final table in <String>[
          'purchases',
          'purchase_items',
          'stock_movements',
          'warehouse_inventory',
          'inventory_batch_balances',
          'journal_entries',
          'journal_lines',
          'account_transactions',
          'sync_events',
          'sync_queue',
        ]) {
          result[table] = (await db.customSelect(
            'SELECT * FROM $table ORDER BY rowid',
          ).get())
              .map((row) => Map<String, Object?>.from(row.data))
              .toList();
        }
        return result;
      }

      final before = await snapshot();
      await db.customStatement('''
        CREATE TEMP TRIGGER m01_w1_fail_purchase_cancel_journal
        BEFORE INSERT ON journal_entries
        WHEN NEW.reference_type = 'purchase'
        BEGIN SELECT RAISE(ABORT, 'injected purchase cancellation failure'); END
      ''');
      try {
        await expectLater(
          store.commerce.cancelPurchase(
            purchase.id,
            reason: 'M01 W1 injected failure',
          ),
          throwsA(anything),
        );
      } finally {
        await db.customStatement(
          'DROP TRIGGER IF EXISTS m01_w1_fail_purchase_cancel_journal',
        );
      }
      expect(await snapshot(), before);
      final inMemory = store.commerce.purchases.singleWhere(
        (candidate) => candidate.id == purchase.id,
      );
      expect(inMemory.status, 'Received');
      expect(inMemory.reversalApplied, isFalse);
      expect(await store.inventory.totalStockFromSqlite(productId), 5);
    },
  );
}
