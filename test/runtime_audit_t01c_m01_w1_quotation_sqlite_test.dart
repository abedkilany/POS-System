import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/purchase_item.dart';
import 'package:ventio/models/sale_item.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  late AppStore store;

  setUp(() async {
    store = await support.readyPhase5SqliteStore();
    await store.catalog.addOrUpdateProduct(support.phase5Product(
      id: 'm01-w1-quote-sqlite-product',
      code: 'W1-QSQL',
      stock: 0,
      price: 10,
      cost: 4,
    ));
    await store.commerce.createPurchase(
      supplierId: 'm01-w1-quote-supplier',
      supplierName: 'W1 Quote Supplier',
      receiveNow: true,
      paymentMethod: 'Credit',
      paymentStatus: 'credit',
      items: const <PurchaseItem>[
        PurchaseItem(
          productId: 'm01-w1-quote-sqlite-product',
          productName: 'W1 Quote Product',
          quantity: 3,
          unitCost: 4,
        ),
      ],
    );
  });

  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'quotation create writes one durable header and exact item row',
    () async {
      final quotation = await store.commerce.createSaleQuotation(
        customerId: 'm01-w1-quote-customer',
        customerName: 'W1 Quote Customer',
        items: const <SaleItem>[
          SaleItem(
            productId: 'm01-w1-quote-sqlite-product',
            productName: 'W1 Quote Product',
            quantity: 2,
            unitPrice: 10,
          ),
        ],
        discount: 3,
        invoiceCurrency: 'USD',
        note: 'W1 durable quotation',
      );

      final db = SqliteMigrationManager.database!;
      final headers = await db.customSelect(
        'SELECT id, customer_id, customer_name, status, discount, '
        'invoice_currency, note, converted_sale_id '
        'FROM sale_quotations WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(quotation.id)],
      ).get();
      expect(headers, hasLength(1));
      expect(headers.single.read<String>('id'), quotation.id);
      expect(headers.single.read<String>('customer_id'), 'm01-w1-quote-customer');
      expect(headers.single.read<String>('customer_name'), 'W1 Quote Customer');
      expect(headers.single.read<String>('status'), 'Draft');
      expect(headers.single.read<double>('discount'), 3);
      expect(headers.single.read<String>('invoice_currency'), 'USD');
      expect(headers.single.read<String>('note'), 'W1 durable quotation');
      expect(headers.single.read<String>('converted_sale_id'), isEmpty);

      final lines = await db.customSelect(
        'SELECT sale_quotation_id, line_no, product_id, product_name, '
        'quantity, unit_price, unit_name, base_quantity, conversion_to_base '
        'FROM sale_quotation_items WHERE sale_quotation_id = ? ORDER BY line_no',
        variables: <Variable<Object>>[Variable<String>(quotation.id)],
      ).get();
      expect(lines, hasLength(1));
      expect(lines.single.read<String>('sale_quotation_id'), quotation.id);
      expect(lines.single.read<int>('line_no'), 0);
      expect(lines.single.read<String>('product_id'), 'm01-w1-quote-sqlite-product');
      expect(lines.single.read<String>('product_name'), 'W1 Quote Product');
      expect(lines.single.read<double>('quantity'), 2);
      expect(lines.single.read<double>('unit_price'), 10);
      expect(lines.single.read<double>('base_quantity'), 2);
      expect(lines.single.read<double>('conversion_to_base'), 1);
      expect(await store.inventory.totalStockFromSqlite('m01-w1-quote-sqlite-product'), 3);
    },
  );

  test(
    'cancelling a quotation-converted sale retains its quote link and reverses effects',
    () async {
      const productId = 'm01-w1-quote-sqlite-product';
      final quotation = await store.commerce.createSaleQuotation(
        customerId: 'm01-w1-quote-reversal-customer',
        customerName: 'W1 Quote Reversal Customer',
        items: const <SaleItem>[
          SaleItem(
            productId: productId,
            productName: 'W1 Quote Product',
            quantity: 2,
            unitPrice: 10,
          ),
        ],
        discount: 2,
        invoiceCurrency: 'USD',
      );
      final sale = await store.commerce.convertSaleQuotationToSale(
        quotation.id,
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
      );
      expect(sale.invoiceTotal, 18);
      expect(await store.inventory.totalStockFromSqlite(productId), 1);

      await store.commerce.cancelSale(sale.id);

      final db = SqliteMigrationManager.database!;
      final quoteRow = await db.customSelect(
        'SELECT status, converted_sale_id FROM sale_quotations WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(quotation.id)],
      ).getSingle();
      expect(quoteRow.read<String>('status'), 'Converted');
      expect(quoteRow.read<String>('converted_sale_id'), sale.id);
      final saleRow = await db.customSelect(
        'SELECT status FROM sales WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(sale.id)],
      ).getSingle();
      expect(saleRow.read<String>('status'), 'Cancelled');
      expect(await store.inventory.totalStockFromSqlite(productId), 3);

      final journalFamily = await db.customSelect(
        'SELECT id, reference_id, reversed_entry_id, status FROM journal_entries '
        "WHERE reference_type = 'sale' AND reference_id = ? AND deleted_at = '' "
        'UNION ALL '
        'SELECT id, reference_id, reversed_entry_id, status FROM journal_entries '
        "WHERE reversed_entry_id IN (SELECT id FROM journal_entries "
        "WHERE reference_type = 'sale' AND reference_id = ?) AND deleted_at = ''",
        variables: <Variable<Object>>[
          Variable<String>(sale.id),
          Variable<String>(sale.id),
        ],
      ).get();
      expect(journalFamily, hasLength(2));
      final original = journalFamily
          .where((row) => row.read<String>('reference_id') == sale.id)
          .single;
      final reversal = journalFamily
          .where(
            (row) =>
                row.data['reversed_entry_id'] == original.read<String>('id'),
          )
          .single;
      expect(original.read<String>('status'), 'reversed');
      expect(reversal.read<String>('status'), 'posted');
    },
  );
}
