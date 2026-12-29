import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/purchase_item.dart';
import 'package:ventio/models/sale.dart';
import 'package:ventio/models/sale_item.dart';
import 'package:ventio/models/sale_quotation.dart';
import 'package:ventio/models/tax_profile.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

const _productId = 'audit-r38-product';
const _customerId = 'audit-r38-customer';

Future<({AppStore store, SaleQuotation quotation})> _fixture() async {
  final store = await support.readyPhase5SqliteStore();
  await store.catalog.addOrUpdateProduct(
    support
        .phase5Product(id: _productId, code: 'AUD-R38', stock: 0, cost: 4)
        .copyWith(taxProfileId: TaxProfile.exemptId),
  );
  await store.commerce.createPurchase(
    supplierId: 'audit-r38-supplier',
    supplierName: 'Audit quotation supplier',
    receiveNow: true,
    paymentMethod: 'Credit',
    paymentStatus: 'credit',
    items: const [
      PurchaseItem(
        productId: _productId,
        productName: 'Coffee',
        quantity: 5,
        unitCost: 4,
      ),
    ],
  );
  final quotation = await store.commerce.createSaleQuotation(
    customerId: _customerId,
    customerName: 'Audit quotation customer',
    discount: 2,
    items: const [
      SaleItem(
        productId: _productId,
        productName: 'Coffee',
        quantity: 2,
        unitPrice: 10,
      ),
    ],
  );
  return (store: store, quotation: quotation);
}

Future<Sale> _convert(AppStore store, String quotationId) =>
    store.commerce.convertSaleQuotationToSale(
      quotationId,
      paymentMethod: 'Credit',
      paymentStatus: 'credit',
    );

Future<Sale?> _convertOrAlreadyConverted(AppStore store, String id) async {
  try {
    return await _convert(store, id);
  } on StateError catch (error) {
    if (!error.message.toString().contains('already converted')) rethrow;
    return null;
  }
}

Future<QueryRow> _persistedQuotation(String quotationId) =>
    SqliteMigrationManager.database!.customSelect(
      '''
      SELECT status, converted_sale_id
      FROM sale_quotations WHERE id = ? AND deleted_at = ''
      ''',
      variables: <Variable<Object>>[Variable<String>(quotationId)],
    ).getSingle();

Future<List<QueryRow>> _customerInvoices() =>
    SqliteMigrationManager.database!.customSelect(
      '''
      SELECT id, discount, paid_amount, invoice_currency, base_amount
      FROM sales WHERE customer_id = ? AND deleted_at = ''
      ''',
      variables: const <Variable<Object>>[Variable<String>(_customerId)],
    ).get();

Future<String> _expectOneConversion(String quotationId) async {
  final db = SqliteMigrationManager.database!;
  final invoices = await _customerInvoices();
  expect(invoices, hasLength(1));
  final invoice = invoices.single;
  final invoiceId = invoice.read<String>('id');
  final link = await _persistedQuotation(quotationId);
  expect(link.data, {
    'status': 'Converted',
    'converted_sale_id': invoiceId,
  });
  expect(invoice.read<double>('discount'), 2);
  expect(invoice.read<double>('paid_amount'), 0);
  expect(invoice.read<String>('invoice_currency'), 'USD');
  expect(invoice.read<double>('base_amount'), 18);

  final movements = await db.customSelect(
    '''
    SELECT sm.reference_id, sm.quantity, sm.unit_cost,
           bb.quantity AS batch_quantity, w.quantity AS warehouse_quantity
    FROM stock_movements sm
    LEFT JOIN inventory_batch_balances bb ON bb.batch_id = sm.batch_id
      AND bb.store_id = sm.store_id AND bb.warehouse_id = sm.warehouse_id
    LEFT JOIN warehouse_inventory w ON w.product_id = sm.product_id
      AND w.store_id = sm.store_id AND w.warehouse_id = sm.warehouse_id
    WHERE sm.product_id = ? AND sm.movement_type = 'sale' AND sm.deleted_at = ''
    ''',
    variables: const <Variable<Object>>[Variable<String>(_productId)],
  ).get();
  expect(movements.map((row) => row.data), [
    {
      'reference_id': invoiceId,
      'quantity': -2.0,
      'unit_cost': 4.0,
      'batch_quantity': 3.0,
      'warehouse_quantity': 3.0,
    },
  ]);

  final journal = await db.customSelect(
    '''
    SELECT je.id, jl.account_id, jl.debit, jl.credit, jl.currency
    FROM journal_entries je JOIN journal_lines jl ON jl.entry_id = je.id
    WHERE je.reference_id = ? AND je.reference_type = 'sale'
      AND je.status = 'posted' AND je.deleted_at = ''
    ''',
    variables: <Variable<Object>>[Variable<String>(invoiceId)],
  ).get();
  final receivable =
      await AccountingService.resolveAccountRole('accounts_receivable');
  final revenue = await AccountingService.resolveAccountRole('sales_revenue');
  final inventory =
      await AccountingService.resolveAccountRole('inventory_merchandise');
  final cogs = await AccountingService.resolveAccountRole('cogs');
  expect(journal.map((row) => row.read<String>('id')).toSet(), hasLength(1));
  expect(
    journal.map((row) => (
          row.read<String>('account_id'),
          row.read<double>('debit'),
          row.read<double>('credit'),
          row.read<String>('currency'),
        )),
    unorderedEquals([
      (receivable, 18.0, 0.0, 'USD'),
      (revenue, 0.0, 18.0, 'USD'),
      (cogs, 8.0, 0.0, 'USD'),
      (inventory, 0.0, 8.0, 'USD'),
    ]),
  );

  final ledger = await db.customSelect(
    '''
    SELECT reference_id, debit, credit
    FROM account_transactions
    WHERE account_type = 'customer' AND account_id = ? AND deleted_at = ''
    ''',
    variables: const <Variable<Object>>[Variable<String>(_customerId)],
  ).get();
  expect(ledger.map((row) => row.data), [
    {'reference_id': invoiceId, 'debit': 18.0, 'credit': 0.0},
  ]);
  final cash = await db.customSelect(
    '''
    SELECT id FROM cash_ledger_transactions
    WHERE reference_id = ? AND deleted_at = ''
    ''',
    variables: <Variable<Object>>[Variable<String>(invoiceId)],
  ).get();
  expect(cash, isEmpty);
  return invoiceId;
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test('parallel conversions of one quotation post one invoice and stock issue',
      () async {
    final fixture = await _fixture();
    final id = fixture.quotation.id;
    expect(await _customerInvoices(), isEmpty);

    // Five available units let both two-unit commands pass a stock precheck.
    final responses = await Future.wait([
      _convertOrAlreadyConverted(fixture.store, id),
      _convertOrAlreadyConverted(fixture.store, id),
    ]);
    final invoiceId = await _expectOneConversion(id);
    expect(
      responses.whereType<Sale>().map((sale) => sale.id).toSet(),
      {invoiceId},
    );
  });

  test(
    'QUO-002 late quotation link or outbox failure rolls back invoice stock journal and link; retry posts once',
    () async {
      final fixture = await _fixture();
      final db = SqliteMigrationManager.database!;
      final id = fixture.quotation.id;
      expect(await _customerInvoices(), isEmpty);

      Future<Map<String, List<Map<String, Object?>>>> preimages() async {
        final result = <String, List<Map<String, Object?>>>{};
        for (final table in ['sales', 'sale_quotations', 'stock_movements', 'stock_operations',
          'warehouse_inventory', 'inventory_batch_balances', 'journal_entries', 'journal_lines',
          'account_transactions', 'sync_events', 'sync_queue']) {
          result[table] = (await db.customSelect('SELECT * FROM $table').get()).map((row) => row.data).toList();
        }
        return result;
      }
      final before = await preimages();
      final memorySales = fixture.store.commerce.sales.length;
      // Block the conversion link on either a direct update or an upsert.
      // The fixture database is local and the trigger is removed before retry.
      for (final operation in ['INSERT', 'UPDATE']) {
        await db.customStatement('''
          CREATE TEMP TRIGGER audit_quote_link_$operation
          BEFORE $operation ON sale_quotations
          WHEN NEW.converted_sale_id <> ''
          BEGIN SELECT RAISE(ABORT, 'audit quotation link write failure'); END
          ''');
      }
      try {
        await expectLater(
          _convert(fixture.store, id),
          throwsA(
            predicate<Object>((error) =>
                error.toString().contains('audit quotation link write failure')),
          ),
        );
      } finally {
        await db.customStatement('DROP TRIGGER audit_quote_link_INSERT');
        await db.customStatement('DROP TRIGGER audit_quote_link_UPDATE');
      }

      expect(await _customerInvoices(), isEmpty);
      expect(await preimages(), before);
      expect(fixture.store.commerce.sales.length, memorySales);
      await db.customStatement("""
        CREATE TEMP TRIGGER r16_quote_outbox BEFORE INSERT ON sync_events
        WHEN NEW.entity_type = 'sale_quotation' AND NEW.operation = 'convert'
        BEGIN SELECT RAISE(ABORT, 'r16 quote outbox fault'); END
        """);
      try {
        await expectLater(_convert(fixture.store, id), throwsA(predicate<Object>((error) =>
          error.toString().contains('r16 quote outbox fault'))));
      } finally {
        await db.customStatement('DROP TRIGGER r16_quote_outbox');
      }
      expect(await preimages(), before);
      expect(fixture.store.commerce.sales.length, memorySales);
      expect((await _persistedQuotation(id)).data, {
        'status': 'Draft',
        'converted_sale_id': '',
      });
      await fixture.store.runtime.refreshAfterDatabaseChange(
        BusinessSqliteStore.saleQuotationsKey,
      );
      final retry = await _convertOrAlreadyConverted(fixture.store, id);
      final invoiceId = await _expectOneConversion(id);
      if (retry != null) expect(retry.id, invoiceId);
    },
  );
}
