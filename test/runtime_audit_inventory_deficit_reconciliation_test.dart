import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/localized_domain_exception.dart';
import 'package:ventio/core/services/accounting_production_integrity_service.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/purchase.dart';
import 'package:ventio/models/purchase_item.dart';
import 'package:ventio/models/sale.dart';
import 'package:ventio/models/sale_item.dart';
import 'package:ventio/models/tax_profile.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

const _productId = 'audit-deficit-coffee';

Future<void> _addProduct(AppStore store) => store.catalog.addOrUpdateProduct(
      support
          .phase5Product(id: _productId, code: 'AUD-DEF', stock: 0, cost: 5)
          .copyWith(taxProfileId: TaxProfile.exemptId),
    );

Future<Purchase> _receive(AppStore store, double quantity, double cost) =>
    store.commerce.createPurchase(
      supplierId: 'audit-deficit-supplier',
      supplierName: 'Audit credit supplier',
      receiveNow: true,
      paymentStatus: 'credit',
      paymentMethod: 'Credit',
      items: [
        PurchaseItem(
          productId: _productId,
          productName: 'Coffee',
          quantity: quantity,
          unitCost: cost,
        ),
      ],
    );

Future<Sale> _openDeficit(AppStore store) async {
  await store.runtime.updateStoreProfile(
    store.runtime.profile.copyWith(allowNegativeStock: true),
  );
  await _addProduct(store);
  await _receive(store, 2, 5);
  return store.commerce.createSale(
    customerId: 'audit-deficit-customer',
    customerName: 'Audit credit customer',
    paymentMethod: 'Credit',
    paymentStatus: 'credit',
    items: const [
      SaleItem(
        productId: _productId,
        productName: 'Coffee',
        quantity: 4,
        unitPrice: 9,
      ),
    ],
  );
}

Future<QueryRow> _deficit() => SqliteMigrationManager.database!.customSelect(
      '''
      SELECT id, deficit_batch_id, quantity_original, quantity_open,
             provisional_unit_cost, status
      FROM inventory_stock_deficits WHERE product_id = ?
      ''',
      variables: const <Variable<Object>>[Variable<String>(_productId)],
    ).getSingle();

Future<double> _balance(String role) async {
  final id = await AccountingService.resolveAccountRole(role);
  final ledger = await AccountingService.generalLedgerReport(accountId: id);
  return ledger.single.closingBalance;
}

Future<Map<String, Object?>> _valuation(AppStore store) async {
  final db = SqliteMigrationManager.database!;
  final physical = await db.customSelect(
    '''
    SELECT COALESCE(SUM(bb.quantity), 0) AS qty,
           COALESCE(SUM(bb.quantity * b.unit_cost), 0) AS value
    FROM inventory_batch_balances bb JOIN inventory_batches b ON b.id = bb.batch_id
    WHERE bb.product_id = ? AND b.source_type <> 'inventory_deficit'
    ''',
    variables: const <Variable<Object>>[Variable<String>(_productId)],
  ).getSingle();
  final deficit = await _deficit();
  final report = (await AccountingService.inventoryValuationReport())
      .singleWhere((row) => row.productId == _productId);
  final audit = await AccountingProductionIntegrityService(db).audit();
  return {
    'warehouse quantity': await store.inventory.totalStockFromSqlite(_productId),
    'physical quantity': physical.read<double>('qty'),
    'physical value': physical.read<double>('value'),
    'deficit quantity': deficit.read<double>('quantity_open'),
    'deficit status': deficit.read<String>('status'),
    'provisional cost': deficit.read<double>('provisional_unit_cost'),
    'valuation quantity': report.quantity,
    'valuation value': report.totalValue,
    'inventory GL': await _balance('inventory_merchandise'),
    'COGS GL': await _balance('cogs'),
    'integrity GL': audit.inventoryGlBalance,
    'integrity valuation': audit.inventoryValuation,
    'integrity valuation mismatches': audit.issues
        .where((issue) => const {
              'inventory_gl_valuation_mismatch',
              'inventory_semantic_account_mismatch',
            }.contains(issue.code))
        .length,
  };
}

Future<List<QueryRow>> _settlements() =>
    SqliteMigrationManager.database!.customSelect(
      '''
      SELECT s.id, s.quantity, s.provisional_unit_cost, s.actual_unit_cost,
             s.cost_adjustment, s.status, b.source_id AS receipt_id
      FROM inventory_deficit_settlements s
      JOIN inventory_stock_deficits d ON d.id = s.deficit_id
      JOIN inventory_batches b ON b.id = s.incoming_batch_id
      WHERE d.product_id = ?
      ORDER BY s.actual_unit_cost DESC
      ''',
      variables: const <Variable<Object>>[Variable<String>(_productId)],
    ).get();

Future<List<QueryRow>> _adjustmentJournal(String settlementId) =>
    SqliteMigrationManager.database!.customSelect(
      '''
      SELECT je.id, je.reference_no, jl.account_id, jl.debit, jl.credit
      FROM journal_entries je JOIN journal_lines jl ON jl.entry_id = je.id
      WHERE je.status = 'posted' AND je.deleted_at = ''
        AND je.reference_type = 'inventory_deficit_cost_reconciliation'
        AND je.reference_id = ?
      ''',
      variables: <Variable<Object>>[Variable<String>(settlementId)],
    ).get();

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test('negative-stock valuation reconciles through partial and final receipt',
      () async {
    final store = await support.readyPhase5SqliteStore();
    final sale = await _openDeficit(store);
    final original = await _valuation(store);
    final partialReceipt = await _receive(store, 1, 7);
    final partial = await _valuation(store);
    final finalReceipt = await _receive(store, 4, 6);
    final settled = await _valuation(store);
    final settlements = await _settlements();

    // Sale consumes two $5 units and two $5 provisional units. Receipts cover
    // one unit at $7 and one at $6, leaving three $6 units of physical stock.
    expect(
      settlements.map((row) => (
            row.read<String>('receipt_id'),
            row.read<double>('quantity'),
            row.read<double>('provisional_unit_cost'),
            row.read<double>('actual_unit_cost'),
            row.read<double>('cost_adjustment'),
            row.read<String>('status'),
          )),
      [
        (partialReceipt.id, 1.0, 5.0, 7.0, 2.0, 'active'),
        (finalReceipt.id, 1.0, 5.0, 6.0, 1.0, 'active'),
      ],
    );
    final inventory = await AccountingService.resolveAccountRole('inventory_merchandise');
    final cogs = await AccountingService.resolveAccountRole('cogs');
    for (final (settlement, amount) in [(settlements.first, 2.0), (settlements.last, 1.0)]) {
      final journal = await _adjustmentJournal(settlement.read<String>('id'));
      expect(journal.map((row) => row.read<String>('id')).toSet(), hasLength(1));
      expect(journal.map((row) => row.read<String>('reference_no')).toSet(),
          {sale.invoiceNo});
      expect(
        journal.map((row) => (
              row.read<String>('account_id'),
              row.read<double>('debit'),
              row.read<double>('credit'),
            )),
        unorderedEquals([(cogs, amount, 0.0), (inventory, 0.0, amount)]),
      );
    }
    final db = SqliteMigrationManager.database!;
    final dashboard =
        await BusinessSqliteStore.buildDashboardSummary(db, reference: sale.date);
    final originalCost = await db.customSelect(
      '''
      SELECT jl.debit, jl.credit FROM journal_lines jl
      JOIN journal_entries je ON je.id = jl.entry_id
      WHERE je.reference_type = 'sale' AND je.reference_id = ?
        AND je.status = 'posted' AND je.deleted_at = '' AND jl.account_id = ?
      ''',
      variables: <Variable<Object>>[
        Variable<String>(sale.id),
        Variable<String>(cogs),
      ],
    ).getSingle();
    expect(originalCost.data, {'debit': 20.0, 'credit': 0.0});
    expect(
      await db.customSelect(
        "SELECT id FROM cash_ledger_transactions WHERE store_id = ? AND deleted_at = ''",
        variables: <Variable<Object>>[
          Variable<String>(store.runtime.identity.storeId),
        ],
      ).get(),
      isEmpty,
    );
    expect(dashboard['inventoryCostValue'], 18);
    expect(await _balance('accounts_receivable'), 36);
    expect(await _balance('accounts_payable'), 41);
    expect(
      [original, partial, settled],
      [
        {
          'warehouse quantity': -2.0,
          'physical quantity': 0.0,
          'physical value': 0.0,
          'deficit quantity': 2.0,
          'deficit status': 'open',
          'provisional cost': 5.0,
          'valuation quantity': -2.0,
          'valuation value': -10.0,
          'inventory GL': -10.0,
          'COGS GL': 20.0,
          'integrity GL': -10.0,
          'integrity valuation': -10.0,
          'integrity valuation mismatches': 0,
        },
        {
          'warehouse quantity': -1.0,
          'physical quantity': 0.0,
          'physical value': 0.0,
          'deficit quantity': 1.0,
          'deficit status': 'open',
          'provisional cost': 5.0,
          'valuation quantity': -1.0,
          'valuation value': -5.0,
          'inventory GL': -5.0,
          'COGS GL': 22.0,
          'integrity GL': -5.0,
          'integrity valuation': -5.0,
          'integrity valuation mismatches': 0,
        },
        {
          'warehouse quantity': 3.0,
          'physical quantity': 3.0,
          'physical value': 18.0,
          'deficit quantity': 0.0,
          'deficit status': 'resolved',
          'provisional cost': 5.0,
          'valuation quantity': 3.0,
          'valuation value': 18.0,
          'inventory GL': 18.0,
          'COGS GL': 23.0,
          'integrity GL': 18.0,
          'integrity valuation': 18.0,
          'integrity valuation mismatches': 0,
        },
      ],
    );
  });

  test('a missing deficit source cannot silently drop receipt cost reconciliation',
      () async {
    final store = await support.readyPhase5SqliteStore();
    final db = SqliteMigrationManager.database!;
    final sale = await _openDeficit(store);
    final deficit = await _deficit();
    final batchId = deficit.read<String>('deficit_batch_id');
    final movement = await db.customSelect(
      '''
      SELECT id FROM stock_movements WHERE batch_id = ? AND reference_id = ?
        AND movement_type = 'sale' AND quantity < 0 AND deleted_at = ''
      ''',
      variables: <Variable<Object>>[
        Variable<String>(batchId),
        Variable<String>(sale.id),
      ],
    ).getSingle();
    // Fault injection only: suppress the movement used to identify the
    // provisional COGS without changing the existing deficit or sale journal.
    await db.customStatement(
      'UPDATE stock_movements SET deleted_at = ? WHERE id = ?',
      <Object?>[DateTime.now().toUtc().toIso8601String(), movement.read<String>('id')],
    );
    final before = await _valuation(store);
    expect(await _settlements(), isEmpty);
    Purchase? receipt;
    try {
      receipt = await _receive(store, 4, 7);
    } on StateError {
      // Refusing the receipt is a valid outcome if the write is atomic.
    } on LocalizedDomainException {
      // The domain can report a missing dependency through a localized error.
    }

    final after = await _valuation(store);
    final settlements = await _settlements();
    if (receipt == null) {
      expect(after, before);
      expect(settlements, isEmpty);
      final purchases = await db.customSelect(
        "SELECT id FROM purchases WHERE deleted_at = ''",
      ).get();
      expect(purchases, hasLength(1));
      expect(await _balance('accounts_payable'), 10);
    } else {
      expect(settlements, hasLength(1));
      final settlement = settlements.single;
      expect(settlement.read<String>('receipt_id'), receipt.id);
      expect(settlement.read<double>('quantity'), 2);
      expect(settlement.read<double>('cost_adjustment'), 4);
      final entry = await _adjustmentJournal(settlement.read<String>('id'));
      final inventory = await AccountingService.resolveAccountRole('inventory_merchandise');
      final cogs = await AccountingService.resolveAccountRole('cogs');
      expect(
        {
          'warehouse quantity': after['warehouse quantity'],
          'physical quantity': after['physical quantity'],
          'physical value': after['physical value'],
          'deficit status': after['deficit status'],
          'inventory GL': after['inventory GL'],
          'COGS GL': after['COGS GL'],
          'supplier payable': await _balance('accounts_payable'),
          'adjustment lines': entry
              .map((line) => (
                    line.read<String>('account_id'),
                    line.read<double>('debit'),
                    line.read<double>('credit'),
                  ))
              .toSet(),
        },
        {
          'warehouse quantity': 2.0,
          'physical quantity': 2.0,
          'physical value': 14.0,
          'deficit status': 'resolved',
          'inventory GL': 14.0,
          'COGS GL': 24.0,
          'supplier payable': 38.0,
          'adjustment lines': {(cogs, 4.0, 0.0), (inventory, 0.0, 4.0)},
        },
      );
    }
  });

  test('a missing warehouse projection does not silently hide batch value',
      () async {
    final store = await support.readyPhase5SqliteStore();
    final db = SqliteMigrationManager.database!;
    await _addProduct(store);
    final purchase = await _receive(store, 3, 5);
    expect(await _balance('inventory_merchandise'), 15);
    final report = (await AccountingService.inventoryValuationReport()).single;
    expect(report.totalValue, 15);

    // Remove just the projection row. Physical stock and its journal remain
    // available so the report and integrity check can detect the disagreement.
    await db.customStatement(
      'DELETE FROM warehouse_inventory WHERE product_id = ? AND warehouse_id = ?',
      <Object?>[_productId, purchase.warehouseId],
    );
    final audit = await AccountingProductionIntegrityService(db).audit();
    final productIssues = audit.issues
        .where((issue) =>
            issue.entityId == _productId &&
            issue.severity == AccountingIntegritySeverity.critical)
        .toList();
    expect(productIssues.map((issue) => issue.code),
        contains('unified_batch_quantity_mismatch'));
    expect(audit.inventoryGlBalance, 15);
    expect(audit.inventoryValuation, 15);

    double? visibleValue;
    var explicitlyBlocked = false;
    try {
      final rows = await AccountingService.inventoryValuationReport();
      visibleValue = rows
          .where((row) => row.productId == _productId)
          .fold<double>(0, (sum, row) => sum + row.totalValue);
    } on LocalizedDomainException {
      explicitlyBlocked = true;
    } on StateError {
      explicitlyBlocked = true;
    }
    expect(explicitlyBlocked || visibleValue == 15, isTrue,
        reason: 'A report must expose the $15 batch value or reject the inconsistent read.');
    expect(await store.inventory.totalStockFromSqlite(_productId), 0);
    expect(await _balance('inventory_merchandise'), 15);
  });
}
