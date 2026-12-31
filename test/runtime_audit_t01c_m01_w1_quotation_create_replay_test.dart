import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/sale_quotation.dart';
import 'package:ventio/models/sale_item.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  late AppStore store;

  setUp(() async {
    store = await support.readyPhase5SqliteStore();
    await store.catalog.addOrUpdateProduct(support.phase5Product(
      id: 'm01-w1-quotation-replay-product',
      code: 'W1-QREPLAY',
      stock: 5,
      price: 10,
      cost: 4,
    ));
  });

  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'replaying quotation creation persists two documents for the same intent',
    () async {
      Future<SaleQuotation> createSameQuotationIntent() =>
          store.commerce.createSaleQuotation(
            customerId: 'm01-w1-quotation-replay-customer',
            customerName: 'W1 Quotation Replay Customer',
            items: const <SaleItem>[
              SaleItem(
                productId: 'm01-w1-quotation-replay-product',
                productName: 'W1 Quotation Replay Product',
                quantity: 2,
                unitPrice: 10,
              ),
            ],
            discount: 1,
            invoiceCurrency: 'USD',
            note: 'Same quotation replay intent',
          );

      final first = await createSameQuotationIntent();
      final second = await createSameQuotationIntent();
      expect(first.id, isNot(second.id));
      expect(first.quotationNo, isNot(second.quotationNo));

      final db = SqliteMigrationManager.database!;
      final headers = await db.customSelect(
        "SELECT id, quotation_no, customer_id, customer_name, status, discount, "
        "invoice_currency, note FROM sale_quotations "
        "WHERE customer_id = 'm01-w1-quotation-replay-customer' "
        "AND note = 'Same quotation replay intent' ORDER BY id",
      ).get();
      expect(headers, hasLength(2));
      expect(headers.map((row) => row.read<String>('id')).toSet(),
          <String>{first.id, second.id});
      expect(headers.map((row) => row.read<String>('quotation_no')).toSet(),
          <String>{first.quotationNo, second.quotationNo});
      for (final header in headers) {
        expect(header.read<String>('customer_id'),
            'm01-w1-quotation-replay-customer');
        expect(header.read<String>('customer_name'),
            'W1 Quotation Replay Customer');
        expect(header.read<String>('status'), 'Draft');
        expect(header.read<double>('discount'), 1);
        expect(header.read<String>('invoice_currency'), 'USD');
        expect(header.read<String>('note'), 'Same quotation replay intent');
      }

      final lines = await db.customSelect(
        'SELECT sale_quotation_id, product_id, quantity, unit_price '
        'FROM sale_quotation_items WHERE sale_quotation_id IN (?, ?) '
        'ORDER BY sale_quotation_id',
        variables: <Variable<Object>>[
          Variable<String>(first.id),
          Variable<String>(second.id),
        ],
      ).get();
      expect(lines, hasLength(2));
      expect(lines.map((row) => row.read<String>('sale_quotation_id')).toSet(),
          <String>{first.id, second.id});
      for (final line in lines) {
        expect(line.read<String>('product_id'), 'm01-w1-quotation-replay-product');
        expect(line.read<double>('quantity'), 2);
        expect(line.read<double>('unit_price'), 10);
      }
      expect(await store.inventory.totalStockFromSqlite(
          'm01-w1-quotation-replay-product'), 5);
    },
  );
}
