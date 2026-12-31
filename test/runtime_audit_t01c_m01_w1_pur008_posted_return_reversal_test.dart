import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/app_logging_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/purchase_item.dart';
import 'package:ventio/models/sensitive_action.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  late AppStore store;

  setUp(() async {
    store = await support.readyPhase5SqliteStore();
  });

  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-W01-PUR008-REVERSAL edited posted return preserves linked compensations and history',
    () async {
      final database = SqliteMigrationManager.database!;
      const productId = 'm01-w1-pur008-reversal-product';
      const supplierId = 'm01-w1-pur008-reversal-supplier';
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: productId,
          code: 'M01-W1-PUR008-REV',
          stock: 0,
          price: 12,
          cost: 6,
        ),
      );
      final source = await store.commerce.createPurchase(
        supplierId: supplierId,
        supplierName: 'M01 W1 return reversal supplier',
        items: const <PurchaseItem>[
          PurchaseItem(
            productId: productId,
            productName: 'M01 W1 return reversal product',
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
      await store.commerce.returnPurchase(
        source.id,
        reason: 'PUR-008 initial full return',
      );
      await AuditLogger.flushPending();
      final returnedBeforeEdit =
          await store.commerce.reloadPurchaseFromSqlite(source.id);
      expect(returnedBeforeEdit!.status, 'Returned');
      expect(returnedBeforeEdit.reversalApplied, isTrue);
      expect(returnedBeforeEdit.items.single.quantity, 5);

      expect(
        await store.security.authorizeSensitiveAction(
          action: SensitiveAction.purchaseReverse,
          password: 'OwnerPass123',
        ),
        isTrue,
      );
      final edited = await store.commerce.editPurchaseReturn(
        purchaseId: source.id,
        expectedVersion: returnedBeforeEdit.version,
        supplierId: supplierId,
        supplierName: 'M01 W1 return reversal supplier',
        items: <PurchaseItem>[
          PurchaseItem(
            lineId: source.items.single.lineId,
            sourceLineId: source.items.single.lineId,
            productId: productId,
            productName: 'M01 W1 return reversal product',
            quantity: 3,
            unitCost: 6,
          ),
        ],
      );
      await AuditLogger.flushPending();

      final persisted = await database.customSelect(
        'SELECT status, version, reversal_applied, subtotal FROM purchases '
        'WHERE id = ? AND deleted_at = ?',
        variables: <Variable<Object>>[
          Variable<String>(source.id),
          const Variable<String>(''),
        ],
      ).getSingle();
      expect(persisted.read<String>('status'), 'Returned');
      expect(persisted.read<int>('version'), returnedBeforeEdit.version + 1);
      expect(persisted.read<int>('reversal_applied'), 1);
      expect(persisted.read<double>('subtotal'), 18);
      expect(edited.items.single.quantity, 3);

      final persistedLine = await database.customSelect(
        'SELECT source_line_id, quantity, unit_cost FROM purchase_items '
        'WHERE purchase_id = ?',
        variables: <Variable<Object>>[Variable<String>(source.id)],
      ).getSingle();
      expect(persistedLine.read<String>('source_line_id'),
          source.items.single.lineId);
      expect(persistedLine.read<double>('quantity'), 3);
      expect(persistedLine.read<double>('unit_cost'), 6);

      final movements = await database.customSelect(
        'SELECT id, movement_type, quantity, reversal_of_movement_id, reason '
        'FROM stock_movements WHERE reference_id = ? AND product_id = ? '
        'AND deleted_at = ?',
        variables: <Variable<Object>>[
          Variable<String>(source.id),
          Variable<String>(productId),
          const Variable<String>(''),
        ],
      ).get();
      final receipts = movements
          .where((row) => row.read<String>('movement_type') == 'purchase_receive')
          .toList(growable: false);
      expect(receipts, hasLength(2));
      final rebuiltReceipt = receipts.singleWhere((row) =>
          row.read<String>('reason') ==
          'Purchase return edited - rebuilt receipt');
      expect(rebuiltReceipt.read<double>('quantity'), 3);
      final reversalRows = movements
          .where((row) =>
              row.read<String>('reversal_of_movement_id').isNotEmpty)
          .toList(growable: false);
      expect(reversalRows, hasLength(2));
      for (final receipt in receipts) {
        final linkedReversal = reversalRows.singleWhere((row) =>
            row.read<String>('reversal_of_movement_id') ==
            receipt.read<String>('id'));
        expect(linkedReversal.read<double>('quantity'),
            closeTo(-receipt.read<double>('quantity'), 0.000001));
      }
      final netMovement = await database.customSelect(
        'SELECT COALESCE(SUM(quantity), 0) AS quantity FROM stock_movements '
        'WHERE reference_id = ? AND product_id = ? AND deleted_at = ?',
        variables: <Variable<Object>>[
          Variable<String>(source.id),
          Variable<String>(productId),
          const Variable<String>(''),
        ],
      ).getSingle();
      expect(netMovement.read<double>('quantity'), closeTo(0, 0.000001));

      final journalEntries = await database.customSelect(
        "SELECT id, reference_id, reversed_entry_id, status "
        "FROM journal_entries WHERE reference_type IN ('purchase', 'purchase_reversal') "
        "AND (reference_id = ? OR reference_id LIKE ?) AND deleted_at = ?",
        variables: <Variable<Object>>[
          Variable<String>(source.id),
          Variable<String>('${source.id}:purchase_edit:%'),
          const Variable<String>(''),
        ],
      ).get();
      final journalReversals = journalEntries
          .where((row) => row.read<String>('reversed_entry_id').isNotEmpty)
          .toList(growable: false);
      expect(journalReversals, hasLength(2));
      for (final reversal in journalReversals) {
        final originalId = reversal.read<String>('reversed_entry_id');
        final original = journalEntries.singleWhere(
            (row) => row.read<String>('id') == originalId);
        expect(original.read<String>('status'), 'reversed');
        expect(reversal.read<String>('status'), 'posted');
        final originalTotals = await database.customSelect(
          'SELECT COALESCE(SUM(debit), 0) AS debit, '
          'COALESCE(SUM(credit), 0) AS credit FROM journal_lines '
          'WHERE entry_id = ?',
          variables: <Variable<Object>>[Variable<String>(originalId)],
        ).getSingle();
        final reversalTotals = await database.customSelect(
          'SELECT COALESCE(SUM(debit), 0) AS debit, '
          'COALESCE(SUM(credit), 0) AS credit FROM journal_lines '
          'WHERE entry_id = ?',
          variables: <Variable<Object>>[
            Variable<String>(reversal.read<String>('id')),
          ],
        ).getSingle();
        expect(reversalTotals.read<double>('debit'),
            closeTo(originalTotals.read<double>('credit'), 0.000001));
        expect(reversalTotals.read<double>('credit'),
            closeTo(originalTotals.read<double>('debit'), 0.000001));
      }
      final activeJournals = await database.customSelect(
        "SELECT COUNT(*) AS n FROM journal_entries je "
        "WHERE je.reference_type = 'purchase' "
        'AND (je.reference_id = ? OR je.reference_id LIKE ?) '
        "AND je.status = 'posted' AND je.deleted_at = '' "
        'AND NOT EXISTS (SELECT 1 FROM journal_entries rev '
        'WHERE rev.reversed_entry_id = je.id AND rev.status = ? '
        'AND rev.deleted_at = ?)',
        variables: <Variable<Object>>[
          Variable<String>(source.id),
          Variable<String>('${source.id}:purchase_edit:%'),
          const Variable<String>('posted'),
          const Variable<String>(''),
        ],
      ).getSingle();
      expect(activeJournals.read<int>('n'), 0);

      final supplierLedger = await database.customSelect(
        "SELECT transaction_type, debit, credit FROM account_transactions "
        "WHERE account_type = 'supplier' AND account_id = ? "
        'AND reference_id = ? AND deleted_at = ?',
        variables: <Variable<Object>>[
          Variable<String>(supplierId),
          Variable<String>(source.id),
          const Variable<String>(''),
        ],
      ).get();
      expect(supplierLedger, hasLength(2));
      final invoice = supplierLedger.singleWhere(
          (row) => row.read<String>('transaction_type') == 'purchaseInvoice');
      final returnLedger = supplierLedger.singleWhere(
          (row) => row.read<String>('transaction_type') == 'purchaseReturn');
      expect(invoice.read<double>('credit'), 18);
      expect(returnLedger.read<double>('debit'), 18);

      final cashRows = await database.customSelect(
        'SELECT id FROM cash_ledger_transactions WHERE reference_id = ? '
        'AND deleted_at = ?',
        variables: <Variable<Object>>[
          Variable<String>(source.id),
          const Variable<String>(''),
        ],
      ).get();
      expect(cashRows, isEmpty);

      final auditRows = await database.customSelect(
        "SELECT action FROM audit_logs WHERE entity_type = 'purchase' "
        'AND entity_id = ? AND action IN (?, ?)',
        variables: <Variable<Object>>[
          Variable<String>(source.id),
          const Variable<String>('return'),
          const Variable<String>('edit_return'),
        ],
      ).get();
      expect(auditRows.map((row) => row.read<String>('action')),
          unorderedEquals(<String>['return', 'edit_return']));

      final syncRows = await database.customSelect(
        "SELECT operation FROM sync_events WHERE entity_type = 'purchase' "
        'AND entity_id = ?',
        variables: <Variable<Object>>[Variable<String>(source.id)],
      ).get();
      expect(syncRows.map((row) => row.read<String>('operation')),
          containsAll(<String>['return', 'edit_return']));
    },
  );
}
