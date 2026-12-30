import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/services/invoice_pdf_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/purchase_item.dart';
import 'package:ventio/models/sale.dart';
import 'package:ventio/models/sale_item.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

const _productId = 'w01-coffee';
const _customerId = 'w01-customer';

Future<AppStore> _openSalesFixture() async {
  final store = await support.readyPhase5SqliteStore();
  await store.catalog.addOrUpdateProduct(support.phase5Product(
    id: _productId,
    code: 'W01-COFFEE',
    name: 'Coffee',
    stock: 0,
    price: 10,
    cost: 4,
  ));
  await store.commerce.createPurchase(
    supplierId: 'w01-supplier',
    supplierName: 'W01 supplier',
    receiveNow: true,
    paymentMethod: 'Credit',
    paymentStatus: 'credit',
    items: const <PurchaseItem>[
      PurchaseItem(
        productId: _productId,
        productName: 'Coffee',
        quantity: 10,
        unitCost: 4,
      ),
    ],
  );
  return store;
}

Future<AppStore> _reopenPersistedSalesStore() async {
  await support.shutdownPhase5SqliteStoreForTesting();
  final status = await SqliteMigrationManager.initializeFromExistingSqliteIfValidated();
  if (!status.sqliteFoundationReady || SqliteMigrationManager.database == null) {
    throw StateError('The persisted SQLite fixture did not reopen.');
  }
  await LocalDatabaseService.useSqliteDatabaseForTesting(
    SqliteMigrationManager.database!,
  );
  await LocalDatabaseService.initialize();
  final store = AppStore();
  await store.runtime.initialize();
  return store;
}

Future<void> _closeReopenedSalesStore(AppStore store) async {
  await store.runtime.prepareForShutdown();
  store.dispose();
  await LocalDatabaseService.flushPendingWrites();
  await LocalDatabaseService.resetForTesting();
}

Future<Sale> _postCreditSale(AppStore store, {double discount = 0}) =>
    store.commerce.createSale(
      customerId: _customerId,
      customerName: 'W01 customer',
      paymentMethod: 'Credit',
      paymentStatus: 'credit',
      discount: discount,
      items: const <SaleItem>[
        SaleItem(
          productId: _productId,
          productName: 'Coffee',
          quantity: 3,
          unitPrice: 10,
        ),
      ],
    );

Future<Map<String, List<Map<String, Object?>>>> _businessSnapshot() async {
  final result = <String, List<Map<String, Object?>>>{};
  for (final table in <String>[
    'sales',
    'sale_items',
    'stock_movements',
    'warehouse_inventory',
    'inventory_batch_balances',
    'journal_entries',
    'journal_lines',
    'payment_vouchers',
    'payment_allocations',
    'account_transactions',
    'sync_queue',
  ]) {
    final rows = await SqliteMigrationManager.database!
        .customSelect('SELECT * FROM $table ORDER BY rowid')
        .get();
    result[table] = rows
        .map((row) => Map<String, Object?>.from(row.data))
        .toList();
  }
  return result;
}


void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test('AUD-T01C-W01-0033 invoice sharing sends the built PDF and changes no sale data',
      () async {
    final store = await _openSalesFixture();
    final sale = await _postCreditSale(store);
    final before = await _businessSnapshot();
    final sharedFiles = <Map<String, Object?>>[];
    const channel = MethodChannel('net.nfet.printing');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      if (call.method != 'sharePdf') return null;
      final arguments = Map<String, Object?>.from(call.arguments as Map);
      sharedFiles.add(arguments);
      return 1;
    });
    try {
      await Future.wait(<Future<bool>>[
        InvoicePdfService.shareInvoice(
          sale: sale,
          profile: store.runtime.profile,
          locale: const Locale('en'),
        ),
        InvoicePdfService.shareInvoice(
          sale: sale,
          profile: store.runtime.profile,
          locale: const Locale('en'),
        ),
      ]);
    } finally {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    }
    expect(sharedFiles, hasLength(2));
    for (final file in sharedFiles) {
      expect(file['name'], '${sale.invoiceNo}.pdf');
      final bytes = file['doc'] as List<int>;
      expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
    }
    expect(await _businessSnapshot(), before);
  });

  test('AUD-T01C-W01-0038 invoice PDF sharing works from a reopened sale',
      () async {
    final store = await _openSalesFixture();
    final sale = await _postCreditSale(store);
    final reopened = await _reopenPersistedSalesStore();
    addTearDown(() => _closeReopenedSalesStore(reopened));
    final persistedSale = reopened.commerce.sales.singleWhere(
      (candidate) => candidate.id == sale.id,
    );
    final sharedFiles = <Map<String, Object?>>[];
    const channel = MethodChannel('net.nfet.printing');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      if (call.method != 'sharePdf') return null;
      sharedFiles.add(Map<String, Object?>.from(call.arguments as Map));
      return 1;
    });
    try {
      await InvoicePdfService.shareInvoice(
        sale: persistedSale,
        profile: reopened.runtime.profile,
        locale: const Locale('en'),
      );
    } finally {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    }
    expect(sharedFiles, hasLength(1));
    expect(sharedFiles.single['name'], '${sale.invoiceNo}.pdf');
    final bytes = sharedFiles.single['doc'] as List<int>;
    expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
  });
}

