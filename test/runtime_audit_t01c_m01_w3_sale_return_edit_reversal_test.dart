import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/models/purchase_item.dart';
import 'package:ventio/models/sale_item.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  // AUD-T01C-M01-W3-SAL008-REVERSAL
  test('editing the latest sale return compensates its prior durable effects',
      () async {
    final store = await support.readyPhase5SqliteStore();
    const productId = 'm01-w3-sal008-reversal-product';
    const customerId = 'm01-w3-sal008-reversal-customer';
    await store.catalog.addOrUpdateProduct(
      support.phase5Product(
        id: productId,
        code: 'M01-W3-SAL008-REVERSAL',
        name: 'Sale return reversal probe',
        stock: 0,
        price: 10,
        cost: 2,
      ),
    );
    await store.commerce.createPurchase(
      supplierId: 'm01-w3-sal008-reversal-supplier',
      supplierName: 'Sale return reversal supplier',
      receiveNow: true,
      paymentMethod: 'Credit',
      paymentStatus: 'credit',
      items: const <PurchaseItem>[
        PurchaseItem(
          productId: productId,
          productName: 'Sale return reversal probe',
          quantity: 5,
          unitCost: 2,
        ),
      ],
    );
    final sale = await store.commerce.createSale(
      customerId: customerId,
      customerName: 'Sale return reversal customer',
      paymentMethod: 'Credit',
      paymentStatus: 'credit',
      items: const <SaleItem>[
        SaleItem(
          productId: productId,
          productName: 'Sale return reversal probe',
          unitPrice: 10,
          quantity: 2,
        ),
      ],
    );
    final originalReturn = await store.commerce.returnSale(sale.id);
    expect(
      await support.sqliteWarehouseQuantity(
        productId: productId,
        warehouseId: sale.warehouseId,
        storeId: store.runtime.identity.storeId,
      ),
      5,
    );

    final editedReturn = await store.commerce.editSaleReturn(
      creditNoteId: originalReturn.id,
      expectedVersion: originalReturn.version,
      returnedQuantities: const <String, double>{productId: 1},
    );
    final db = SqliteMigrationManager.database!;
    // AUD-T01C-M01-W3-SAL008-PHYSICAL-READS-WRITES
    final durableCreditNotes = await db.customSelect(
      'SELECT value FROM settings WHERE key = ? '
      'UNION ALL SELECT value FROM local_key_values WHERE key = ? LIMIT 1',
      variables: const <Variable<Object>>[
        Variable<String>('credit_notes_v1'),
        Variable<String>('credit_notes_v1'),
      ],
    ).getSingle();
    final notes = (jsonDecode(durableCreditNotes.read<String>('value'))
            as List<dynamic>)
        .whereType<Map<String, dynamic>>()
        .toList(growable: false);
    final durableNote = notes.singleWhere(
      (note) => note['id'] == originalReturn.id,
    );
    final originalJournal = await db.customSelect(
      'SELECT status, reference_id FROM journal_entries '
      'WHERE reference_type = ? AND reference_id = ? AND deleted_at = \'\'',
      variables: <Variable<Object>>[
        const Variable<String>('sale_return'),
        Variable<String>(originalReturn.id),
      ],
    ).getSingle();
    final reversalJournalCount = await db.customSelect(
      'SELECT COUNT(*) AS row_count FROM journal_entries '
      'WHERE reversed_entry_id IN (SELECT id FROM journal_entries '
      'WHERE reference_type = ? AND reference_id = ? AND deleted_at = \'\') '
      'AND status = ? AND deleted_at = \'\'',
      variables: <Variable<Object>>[
        const Variable<String>('sale_return'),
        Variable<String>(originalReturn.id),
        const Variable<String>('posted'),
      ],
    ).getSingle();
    final durableSale = await db.customSelect(
      'SELECT status FROM sales WHERE id = ?',
      variables: <Variable<Object>>[Variable<String>(sale.id)],
    ).getSingle();
    // AUD-T01C-M01-W3-SAL008-CROSS-MODULE
    final durableCustomerBalance = await db.customSelect(
      'SELECT COUNT(*) AS row_count, '
      'CAST(COALESCE(SUM(debit - credit), 0) AS REAL) AS balance '
      'FROM account_transactions WHERE account_type = ? AND account_id = ? '
      'AND deleted_at = \'\'',
      variables: const <Variable<Object>>[
        Variable<String>('customer'),
        Variable<String>(customerId),
      ],
    ).getSingle();

    expect(editedReturn.version, originalReturn.version + 1);
    expect(editedReturn.items.single.quantity, 1);
    expect(durableNote['version'], originalReturn.version + 1);
    expect(durableNote['originalSaleId'], sale.id);
    expect(originalJournal.read<String>('status'), 'reversed');
    expect(originalJournal.read<String>('reference_id'), originalReturn.id);
    expect(reversalJournalCount.read<int>('row_count'), 1);
    expect(durableSale.read<String>('status'), 'Partially Returned');
    expect(durableCustomerBalance.read<int>('row_count'), greaterThan(0));
    expect(durableCustomerBalance.read<double>('balance'), 10);
    expect(
      await support.sqliteWarehouseQuantity(
        productId: productId,
        warehouseId: sale.warehouseId,
        storeId: store.runtime.identity.storeId,
      ),
      4,
    );
  });
}
