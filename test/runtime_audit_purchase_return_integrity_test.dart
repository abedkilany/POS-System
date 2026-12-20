import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_production_integrity_service.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/purchase.dart';
import 'package:ventio/models/purchase_item.dart';
import 'package:ventio/models/sensitive_action.dart';
import 'package:ventio/models/tax_profile.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Future<void> _setVatRate(AppStore store, double rate, int version) async {
  final profile = store.runtime.profile;
  await store.runtime.updateStoreProfile(
    profile.copyWith(
      taxProfiles: <TaxProfile>[
        for (final tax in profile.taxProfiles)
          if (tax.id == TaxProfile.standardId)
            tax.copyWith(ratePercent: rate)
          else
            tax,
      ],
      defaultTaxProfileId: TaxProfile.standardId,
      taxConfigurationVersion: version,
    ),
  );
}

Future<Purchase> _receivePurchase(
  AppStore store, {
  required String productId,
  required String taxProfileId,
  required double unitCost,
}) async {
  await store.catalog.addOrUpdateProduct(
    support
        .phase5Product(id: productId, code: productId, stock: 0, cost: unitCost)
        .copyWith(taxProfileId: taxProfileId),
  );
  return store.commerce.createPurchase(
    supplierId: 'supplier-$productId',
    supplierName: 'Audit supplier $productId',
    receiveNow: true,
    paymentStatus: 'credit',
    paymentMethod: 'Credit',
    items: <PurchaseItem>[
      PurchaseItem(
        productId: productId,
        productName: 'Coffee',
        quantity: 2,
        unitCost: unitCost,
      ),
    ],
  );
}

Future<Purchase> _returnOne(AppStore store, Purchase source) async {
  expect(
    await store.security.authorizeSensitiveAction(
      action: SensitiveAction.purchaseReverse,
      password: 'OwnerPass123',
    ),
    isTrue,
  );
  final line = source.items.single;
  return store.commerce.createPurchaseReturn(
    sourcePurchaseId: source.id,
    items: <PurchaseItem>[
      PurchaseItem(
        sourceLineId: line.lineId,
        productId: line.productId,
        productName: line.productName,
        quantity: 1,
        unitCost: line.unitCost,
      ),
    ],
    reason: 'Disposable partial purchase return',
  );
}

Future<List<QueryRow>> _journal(Purchase purchase) {
  return SqliteMigrationManager.database!.customSelect(
    '''
    SELECT je.id, je.reference_type, je.reference_no, je.entry_date,
           je.store_id, je.branch_id, jl.account_id, jl.debit, jl.credit,
           jl.currency, jl.party_id
    FROM journal_entries je
    JOIN journal_lines jl ON jl.entry_id = je.id
    WHERE je.reference_id = ? AND je.status = 'posted' AND je.deleted_at = ''
    ORDER BY jl.line_no
    ''',
    variables: <Variable<Object>>[Variable<String>(purchase.id)],
  ).get();
}

Iterable<(String, double, double)> _amounts(List<QueryRow> rows) =>
    rows.map((row) => (
          row.read<String>('account_id'),
          row.read<double>('debit'),
          row.read<double>('credit'),
        ));

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'a taxed partial purchase return reverses original net cost and input VAT',
    () async {
      final store = await support.readyPhase5SqliteStore();
      final db = SqliteMigrationManager.database!;
      await _setVatRate(store, 10, 1);
      final source = await _receivePurchase(
        store,
        productId: 'AUD-R55-TAXED',
        taxProfileId: TaxProfile.standardId,
        unitCost: 110,
      );
      final inventory =
          await AccountingService.resolveAccountRole('inventory_merchandise');
      final inputVat = await AccountingService.resolveAccountRole('purchase_tax');
      final payables =
          await AccountingService.resolveAccountRole('accounts_payable');
      expect(<String>{inventory, inputVat, payables}, hasLength(3));
      expect(source.postedSnapshot!.totals.tax, 20);
      expect(_amounts(await _journal(source)), unorderedEquals([
        (inventory, 200.0, 0.0),
        (inputVat, 20.0, 0.0),
        (payables, 0.0, 220.0),
      ]));

      // The original $110 gross unit comprised $100 inventory and $10 VAT.
      // Changing the live rate to 20% must preserve that split on the return.
      await _setVatRate(store, 20, 2);
      final returned = await _returnOne(store, source);
      final byReturnId = <Variable<Object>>[Variable<String>(returned.id)];
      final persisted = await db.customSelect(
        '''
        SELECT p.source_purchase_id, p.document_type, p.paid_amount,
               pi.source_line_id, pi.quantity, pi.unit_cost
        FROM purchases p JOIN purchase_items pi ON pi.purchase_id = p.id
        WHERE p.id = ? AND p.deleted_at = ''
        ''',
        variables: byReturnId,
      ).getSingle();
      expect(persisted.data, <String, Object?>{
        'source_purchase_id': source.id,
        'document_type': 'purchase_return',
        'paid_amount': 0.0,
        'source_line_id': source.items.single.lineId,
        'quantity': 1.0,
        'unit_cost': 110.0,
      });

      final stock = await db.customSelect(
        '''
        SELECT m.quantity AS movement_quantity, m.unit_cost AS movement_cost,
               r.reference_id AS receipt_id, r.batch_id AS receipt_batch_id,
               m.batch_id AS return_batch_id, bb.quantity AS batch_quantity,
               b.unit_cost AS batch_cost, w.quantity AS warehouse_quantity
        FROM stock_movements m
        JOIN stock_movements r ON r.id = m.source_movement_id
        JOIN inventory_batches b ON b.id = m.batch_id
        JOIN inventory_batch_balances bb ON bb.batch_id = m.batch_id
          AND bb.store_id = m.store_id AND bb.warehouse_id = m.warehouse_id
        JOIN warehouse_inventory w ON w.store_id = m.store_id
          AND w.warehouse_id = m.warehouse_id AND w.product_id = m.product_id
        WHERE m.reference_id = ? AND m.movement_type = 'purchase_return'
          AND r.movement_type = 'purchase_receive'
          AND m.deleted_at = '' AND r.deleted_at = ''
        ''',
        variables: byReturnId,
      ).getSingle();
      expect(stock.read<double>('movement_quantity'), -1);
      expect(stock.read<double>('movement_cost'), 100);
      expect(stock.read<String>('receipt_id'), source.id);
      expect(stock.read<String>('return_batch_id'), isNotEmpty);
      expect(stock.read<String>('return_batch_id'),
          stock.read<String>('receipt_batch_id'));
      expect(stock.read<double>('batch_quantity'), 1);
      expect(stock.read<double>('batch_cost'), 100);
      expect(stock.read<double>('warehouse_quantity'), 1);

      final supplier = await db.customSelect(
        '''
        SELECT transaction_type, debit, credit
        FROM account_transactions
        WHERE account_type = 'supplier' AND account_id = ? AND deleted_at = ''
        ORDER BY credit DESC
        ''',
        variables: <Variable<Object>>[Variable<String>(source.supplierId)],
      ).get();
      expect(
        supplier.map((row) => (
              row.read<String>('transaction_type'),
              row.read<double>('debit'),
              row.read<double>('credit'),
            )),
        orderedEquals([
          ('purchaseInvoice', 0.0, 220.0),
          ('purchaseReturn', 110.0, 0.0),
        ]),
      );
      final cash = await db.customSelect(
        '''
        SELECT id FROM cash_ledger_transactions
        WHERE reference_id IN (?, ?) AND deleted_at = ''
        ''',
        variables: <Variable<Object>>[
          Variable<String>(source.id),
          ...byReturnId,
        ],
      ).get();

      final lines = await _journal(returned);
      expect(lines.map((row) => row.read<String>('id')).toSet(), hasLength(1));
      for (final line in lines) {
        expect(line.read<String>('reference_type'), 'purchase_return');
        expect(line.read<String>('reference_no'), returned.purchaseNo);
        expect(line.read<String>('store_id'), store.runtime.identity.storeId);
        expect(line.read<String>('branch_id'), store.runtime.identity.branchId);
        expect(line.read<String>('currency'), 'USD');
        expect(
          DateTime.parse(line.read<String>('entry_date')).toUtc(),
          returned.date.toUtc(),
        );
      }
      final payableLine =
          lines.singleWhere((line) => line.read<String>('account_id') == payables);
      expect(payableLine.read<String>('party_id'), source.supplierId);

      final inventoryReturnNet = _amounts(lines)
          .where((line) => line.$1 == inventory)
          .fold<double>(0, (net, line) => net + line.$2 - line.$3);
      final taxReport = await AccountingService.taxReport();
      expect(
        {
          'remaining inventory in GL': 200 + inventoryReturnNet,
          'report input VAT': taxReport.inputTax,
          'report net tax payable': taxReport.netTaxPayable,
          'cash movements': cash.length,
          'return lines': lines.length,
          'return journal': _amounts(lines).toSet(),
        },
        {
          'remaining inventory in GL': 100.0,
          'report input VAT': 10.0,
          'report net tax payable': -10.0,
          'cash movements': 0,
          'return lines': 3,
          'return journal': {
            (payables, 110.0, 0.0),
            (inventory, 0.0, 100.0),
            (inputVat, 0.0, 10.0),
          },
        },
      );
    },
  );

  test(
    'the integrity audit accepts active journals for taxed and exempt purchase returns',
    () async {
      final store = await support.readyPhase5SqliteStore();
      await _setVatRate(store, 10, 1);
      final taxed = await _receivePurchase(
        store,
        productId: 'AUD-R56-TAXED',
        taxProfileId: TaxProfile.standardId,
        unitCost: 110,
      );
      final exempt = await _receivePurchase(
        store,
        productId: 'AUD-R56-EXEMPT',
        taxProfileId: TaxProfile.exemptId,
        unitCost: 40,
      );
      final taxedReturn = await _returnOne(store, taxed);
      final exemptReturn = await _returnOne(store, exempt);
      for (final returned in [taxedReturn, exemptReturn]) {
        final lines = await _journal(returned);
        expect(lines.map((row) => row.read<String>('id')).toSet(), hasLength(1));
        expect(
          lines.map((row) => row.read<String>('reference_type')).toSet(),
          {'purchase_return'},
        );
      }

      final report = await AccountingProductionIntegrityService(
        SqliteMigrationManager.database!,
      ).audit();
      final documentIds = {taxed.id, exempt.id, taxedReturn.id, exemptReturn.id};
      expect(
        report.issues
            .where((issue) => documentIds.contains(issue.entityId))
            .map((issue) => (issue.entityId, issue.code)),
        isEmpty,
        reason: 'Both receipts and returns have their own active journal.',
      );
    },
  );

  test(
    'the integrity audit detects a missing receipt journal and a mislinked return journal',
    () async {
      final store = await support.readyPhase5SqliteStore();
      final db = SqliteMigrationManager.database!;
      final source = await _receivePurchase(
        store,
        productId: 'AUD-R56-SOURCE',
        taxProfileId: TaxProfile.exemptId,
        unitCost: 40,
      );
      final returned = await _returnOne(store, source);
      final unrelated = await _receivePurchase(
        store,
        productId: 'AUD-R56-MISSING',
        taxProfileId: TaxProfile.exemptId,
        unitCost: 25,
      );
      final returnEntryId = (await _journal(returned)).first.read<String>('id');
      final missingEntryId = (await _journal(unrelated)).first.read<String>('id');

      // Fault injection on disposable rows: preserve the balanced return
      // journal but point it at the wrong document. Hide the other receipt
      // journal to provide an independent missing-journal control.
      await db.transaction(() async {
        await db.customStatement(
          'UPDATE journal_entries SET reference_id = ? WHERE id = ?',
          <Object?>[source.id, returnEntryId],
        );
        await db.customStatement(
          'UPDATE journal_entries SET deleted_at = ? WHERE id = ?',
          <Object?>[DateTime.now().toUtc().toIso8601String(), missingEntryId],
        );
      });

      final report = await AccountingProductionIntegrityService(db).audit();
      final criticalDocumentIds = report.issues
          .where((issue) =>
              issue.severity == AccountingIntegritySeverity.critical &&
              const {'purchase', 'purchase_return'}.contains(issue.entityType))
          .map((issue) => issue.entityId);
      expect(criticalDocumentIds, containsAll([unrelated.id, returned.id]));
      expect(
        criticalDocumentIds,
        isNot(contains(source.id)),
        reason: 'The source receipt still has its own correctly linked journal.',
      );
    },
  );
}
