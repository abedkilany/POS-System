import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/purchase_item.dart';
import 'package:ventio/models/sale_item.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Future<AppStore> _storeWithStock() async {
  final store = await support.readyPhase5SqliteStore();
  await store.catalog.addOrUpdateProduct(support.phase5Product(
    id: 'audit-quote-product', code: 'AUD-Q', stock: 0, price: 10, cost: 4));
  await store.commerce.createPurchase(
    supplierId: 'audit-supplier', supplierName: 'Audit supplier',
    receiveNow: true, paymentMethod: 'Credit', paymentStatus: 'credit',
    items: const [PurchaseItem(productId: 'audit-quote-product',
      productName: 'Coffee', quantity: 5, unitCost: 4)]);
  return store;
}

const _line = <SaleItem>[
  SaleItem(productId: 'audit-quote-product', productName: 'Coffee',
    quantity: 2, unitPrice: 10)
];

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test('quotation validation rejects empty, missing-product and excessive discount inputs', () async {
    final store = await _storeWithStock();
    final before = store.commerce.saleQuotations.length;
    await expectLater(store.commerce.createSaleQuotation(
      customerName: 'Audit customer', items: const []), throwsArgumentError);
    await expectLater(store.commerce.createSaleQuotation(
      customerName: 'Audit customer',
      items: const [SaleItem(productId: 'missing', productName: 'Missing',
        quantity: 1, unitPrice: 10)]), throwsArgumentError);
    await expectLater(store.commerce.createSaleQuotation(
      customerName: 'Audit customer', items: _line, discount: 21),
      throwsArgumentError);
    expect(store.commerce.saleQuotations.length, before);
    expect(await store.inventory.totalStockFromSqlite('audit-quote-product'), 5);
  });

  test('quotation draft has no stock or accounting effect until conversion', () async {
    final store = await _storeWithStock();
    final beforeSales = store.commerce.sales.length;
    final quotation = await store.commerce.createSaleQuotation(
      customerName: 'Audit customer', customerId: 'audit-customer',
      items: _line, discount: 2, note: 'audit');
    expect(quotation.status, 'Draft');
    expect(quotation.customerId, 'audit-customer');
    expect(quotation.total, 18);
    expect(store.commerce.sales.length, beforeSales);
    expect(await store.inventory.totalStockFromSqlite('audit-quote-product'), 5);

    final sale = await store.commerce.convertSaleQuotationToSale(
      quotation.id, paymentMethod: 'Credit', paymentStatus: 'credit');
    expect(sale.total, 18);
    expect(sale.customerId, 'audit-customer');
    expect(await store.inventory.totalStockFromSqlite('audit-quote-product'), 3);
    final converted = store.commerce.saleQuotations.singleWhere((q) => q.id == quotation.id);
    expect(converted.isConverted, isTrue);
    expect(converted.convertedSaleId, sale.id);
    await expectLater(store.commerce.convertSaleQuotationToSale(quotation.id),
      throwsStateError);
  });

  test('deleting a quotation has no effect on sales or stock', () async {
    final store = await _storeWithStock();
    final quotation = await store.commerce.createSaleQuotation(
      customerName: 'Audit customer', items: _line);
    final salesBefore = store.commerce.sales.length;
    await store.commerce.deleteSaleQuotation(quotation.id);
    final deleted = store.commerce.saleQuotations.singleWhere((q) => q.id == quotation.id);
    expect(deleted.isDeleted, isTrue);
    expect(store.commerce.sales.length, salesBefore);
    expect(await store.inventory.totalStockFromSqlite('audit-quote-product'), 5);
  });

  test('delivery note creation is idempotent and never posts stock a second time', () async {
    final store = await _storeWithStock();
    final sale = await store.commerce.createSale(
      customerName: 'Audit customer', paymentMethod: 'Credit',
      paymentStatus: 'credit', items: _line);
    final stockAfterSale = await store.inventory.totalStockFromSqlite('audit-quote-product');
    final note = await store.commerce.createDeliveryNoteFromSale(sale.id, note: 'deliver');
    final retry = await store.commerce.createDeliveryNoteFromSale(sale.id, note: 'ignored on retry');
    expect(retry.id, note.id);
    expect(note.saleId, sale.id);
    expect(note.invoiceNo, sale.invoiceNo);
    expect(note.items.single.quantity, 2);
    expect(await store.inventory.totalStockFromSqlite('audit-quote-product'), stockAfterSale);
    await store.commerce.markDeliveryNoteDelivered(note.id);
    expect(store.commerce.deliveryNotes.singleWhere((n) => n.id == note.id).isDelivered, isTrue);
    await store.commerce.markDeliveryNoteDelivered(note.id);
    expect(await store.inventory.totalStockFromSqlite('audit-quote-product'), stockAfterSale);
    await store.commerce.deleteDeliveryNote(note.id);
    expect(store.commerce.deliveryNotes.singleWhere((n) => n.id == note.id).isDeleted, isTrue);
    expect(await store.inventory.totalStockFromSqlite('audit-quote-product'), stockAfterSale);
  });

  test('cancelled sale cannot create a delivery note', () async {
    final store = await _storeWithStock();
    final sale = await store.commerce.createSale(
      customerName: 'Audit customer', paymentMethod: 'Credit',
      paymentStatus: 'credit', items: _line);
    await store.commerce.cancelSale(sale.id);
    await expectLater(store.commerce.createDeliveryNoteFromSale(sale.id),
      throwsStateError);
    expect(store.commerce.deliveryNotes, isEmpty);
    expect(await store.inventory.totalStockFromSqlite('audit-quote-product'), 5);
  });
}
