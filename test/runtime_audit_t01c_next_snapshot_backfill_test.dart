import 'dart:io';

import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite3;
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/models/product.dart';
import 'package:ventio/models/purchase_item.dart';
import 'package:ventio/models/sale_item.dart';
import 'package:ventio/models/supplier.dart';

import 'helpers/dart_library_source.dart';
import 'runtime_audit_t01c_m03_fixture.dart';

String _source(String path) => readDartLibrarySource(path);

String _method(String source, String prefix) =>
    extractDartMethodSource(source, prefix);

void main() {
  test(
    'AUD-T01C-R18-A05-SNAPSHOT-BACKFILL-01 sales and purchase snapshots publish only after the paired SQL transaction',
    () {
      final migration = _source('lib/data/app_store_startup_migrations.dart');
      final backfill = _method(
        migration,
        'Future<void> _backfillPostedDocumentSnapshotsIfNeeded()',
      );
      final loading = _source('lib/data/app_store_core_loading.dart');

      expect(backfill, contains('await db.transaction(() async {'));
      expect(
        backfill,
        contains("UPDATE sales SET posted_snapshot_json = ? WHERE id = ? AND posted_snapshot_json = ''"),
      );
      expect(
        backfill,
        contains("UPDATE purchases SET posted_snapshot_json = ? WHERE id = ? AND posted_snapshot_json = ''"),
      );
      expect(
        backfill.indexOf('await db.transaction(() async {'),
        lessThan(backfill.indexOf('// Publish cache changes only after the SQL transaction commits.')),
      );
      expect(backfill, contains('for (final entry in backfilledSales.entries)'));
      expect(backfill, contains('for (final entry in backfilledPurchases.entries)'));
      expect(backfill, isNot(contains('UPDATE stock_movements')));
      expect(backfill, isNot(contains('UPDATE journal_entries')));
      expect(backfill, isNot(contains('UPDATE journal_lines')));
      expect(
        loading,
        contains('ensureSalesPageDataLoaded() async'),
      );
      expect(
        loading,
        contains('ensurePurchasesPageDataLoaded() async'),
      );
      expect(loading, contains('ensureHeavyDataLoaded({bool failOnError = false})'));
      expect(loading, contains('._backfillPostedDocumentSnapshotsIfNeeded()'));
    },
  );

  test('AUX-068 sale and purchase snapshot backfill rolls back together and retries once',
      () async {
    final directory = await Directory.systemTemp.createTemp('t01c-backfill-');
    addTearDown(() async {
      if (await directory.exists()) await directory.delete(recursive: true);
    });
    final file = File('${directory.path}/backfill.sqlite');
    var fixture = await M03Fixture.open(file: file);
    final product = Product(
      id: 't01c-backfill-product',
      code: 'T01C-BACKFILL',
      name: 'Backfill product',
      price: 12,
      cost: 5,
      stock: 10,
      category: 'Audit',
    );
    await fixture.store.catalog.addOrUpdateProduct(product);
    final supplier = Supplier(
      id: 't01c-backfill-supplier',
      name: 'Backfill supplier',
      phone: '',
      address: '',
      notes: '',
    );
    await fixture.store.commerce.addOrUpdateSupplier(supplier);
    final sale = await fixture.store.commerce.createSale(
      customerName: 'Backfill customer',
      items: <SaleItem>[
        SaleItem(productId: product.id, productName: product.name,
            unitPrice: 12, quantity: 1),
      ],
    );
    final purchase = await fixture.store.commerce.createPurchase(
      supplierId: supplier.id,
      supplierName: supplier.name,
      items: <PurchaseItem>[
        PurchaseItem(productId: product.id, productName: product.name,
            quantity: 2, unitCost: 5),
      ],
    );
    final saleId = sale.id;
    final purchaseId = purchase.id;
    final db = fixture.database;
    await db.customUpdate(
      "UPDATE sales SET posted_snapshot_json = '' WHERE id = ?",
      variables: <Variable<Object>>[Variable<String>(saleId)],
    );
    await db.customUpdate(
      "UPDATE purchases SET posted_snapshot_json = '' WHERE id = ?",
      variables: <Variable<Object>>[Variable<String>(purchaseId)],
    );
    await db.customStatement('''
      CREATE TRIGGER fail_purchase_snapshot_backfill
      BEFORE UPDATE OF posted_snapshot_json ON purchases
      WHEN OLD.posted_snapshot_json = ''
      BEGIN SELECT RAISE(ABORT, 'fixture purchase snapshot failure'); END;
    ''');
    await fixture.close();

    await expectLater(M03Fixture.open(file: file), throwsA(anything));
    await LocalDatabaseService.resetForTesting();
    final raw = sqlite3.sqlite3.open(file.path);
    try {
      final failedSales = raw.select(
        'SELECT posted_snapshot_json FROM sales WHERE id = ?',
        <Object?>[saleId],
      );
      final failedPurchases = raw.select(
        'SELECT posted_snapshot_json FROM purchases WHERE id = ?',
        <Object?>[purchaseId],
      );
      expect(failedSales.single['posted_snapshot_json'], '');
      expect(failedPurchases.single['posted_snapshot_json'], '');
      raw.execute('DROP TRIGGER fail_purchase_snapshot_backfill');
    } finally {
      raw.dispose();
    }

    fixture = await M03Fixture.open(file: file);
    final recoveredSale = (await fixture.store.commerce.sales)
        .singleWhere((row) => row.id == saleId);
    final recoveredPurchase = (await fixture.store.commerce.purchases)
        .singleWhere((row) => row.id == purchaseId);
    expect(recoveredSale.postedSnapshot, isNotNull);
    expect(recoveredPurchase.postedSnapshot, isNotNull);
    final saleSnapshot = (await fixture.database.customSelect(
      'SELECT posted_snapshot_json FROM sales WHERE id = ?',
      variables: <Variable<Object>>[Variable<String>(saleId)],
    ).getSingle()).read<String>('posted_snapshot_json');
    final purchaseSnapshot = (await fixture.database.customSelect(
      'SELECT posted_snapshot_json FROM purchases WHERE id = ?',
      variables: <Variable<Object>>[Variable<String>(purchaseId)],
    ).getSingle()).read<String>('posted_snapshot_json');
    expect(saleSnapshot, isNotEmpty);
    expect(purchaseSnapshot, isNotEmpty);
    await fixture.store.runtime.ensureHeavyDataLoaded(failOnError: true);
    expect((await fixture.database.customSelect(
      'SELECT posted_snapshot_json FROM sales WHERE id = ?',
      variables: <Variable<Object>>[Variable<String>(saleId)],
    ).getSingle()).read<String>('posted_snapshot_json'), saleSnapshot);
    expect((await fixture.database.customSelect(
      'SELECT posted_snapshot_json FROM purchases WHERE id = ?',
      variables: <Variable<Object>>[Variable<String>(purchaseId)],
    ).getSingle()).read<String>('posted_snapshot_json'), purchaseSnapshot);
  });
}
