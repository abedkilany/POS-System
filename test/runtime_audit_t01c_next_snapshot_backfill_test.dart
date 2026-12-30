import 'dart:convert';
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

Future<String> _jsonRows(
  dynamic db,
  String query,
  List<Variable<Object>> variables,
) async {
  final rows = await db.customSelect(query, variables: variables).get();
  return jsonEncode(rows.map((row) => row.data).toList(growable: false));
}

Future<Map<String, String>> _seedLegacySnapshots(
  File file,
  Map<String, String> secureValues, {
  bool failPurchaseBackfill = false,
}) async {
  final fixture = await M03Fixture.open(
    file: file,
    secureStorageValues: secureValues,
  );
  try {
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
      paymentMethod: 'Credit',
      paymentStatus: 'unpaid',
      paidAmount: 0,
      items: <SaleItem>[
        SaleItem(
          productId: product.id,
          productName: product.name,
          unitPrice: 12,
          quantity: 1,
        ),
      ],
    );
    final purchase = await fixture.store.commerce.createPurchase(
      supplierId: supplier.id,
      supplierName: supplier.name,
      paymentMethod: 'Credit',
      paymentStatus: 'unpaid',
      paidAmount: 0,
      items: <PurchaseItem>[
        PurchaseItem(productId: product.id, productName: product.name,
            quantity: 2, unitCost: 5),
      ],
    );
    final saleId = sale.id;
    final purchaseId = purchase.id;
    final db = fixture.database;
    final preimage = <String, String>{
      'sale': await _jsonRows(
        db,
        'SELECT * FROM sales WHERE id = ?',
        <Variable<Object>>[Variable<String>(saleId)],
      ),
      'purchase': await _jsonRows(
        db,
        'SELECT * FROM purchases WHERE id = ?',
        <Variable<Object>>[Variable<String>(purchaseId)],
      ),
      'stock': await _jsonRows(
        db,
        'SELECT * FROM stock_movements WHERE reference_id IN (?, ?) ORDER BY id',
        <Variable<Object>>[Variable<String>(saleId), Variable<String>(purchaseId)],
      ),
      'journal': await _jsonRows(
        db,
        'SELECT * FROM journal_entries WHERE reference_id IN (?, ?) ORDER BY id',
        <Variable<Object>>[Variable<String>(saleId), Variable<String>(purchaseId)],
      ),
      'audit': await _jsonRows(
        db,
        'SELECT * FROM audit_logs WHERE entity_id IN (?, ?) ORDER BY id',
        <Variable<Object>>[Variable<String>(saleId), Variable<String>(purchaseId)],
      ),
    };
    await db.customUpdate(
      "UPDATE sales SET posted_snapshot_json = '' WHERE id = ?",
      variables: <Variable<Object>>[Variable<String>(saleId)],
    );
    await db.customUpdate(
      "UPDATE purchases SET posted_snapshot_json = '' WHERE id = ?",
      variables: <Variable<Object>>[Variable<String>(purchaseId)],
    );
    if (failPurchaseBackfill) {
      await db.customStatement('''
        CREATE TRIGGER fail_purchase_snapshot_backfill
        BEFORE UPDATE OF posted_snapshot_json ON purchases
        WHEN OLD.posted_snapshot_json = ''
        BEGIN SELECT RAISE(ABORT, 'fixture purchase snapshot failure'); END;
      ''');
    }
    return <String, String>{
      'saleId': saleId,
      'purchaseId': purchaseId,
      for (final entry in preimage.entries) 'pre_${entry.key}': entry.value,
    };
  } finally {
    await fixture.close();
  }
}

List<Map<String, dynamic>> _preimageRows(String encoded) =>
    (jsonDecode(encoded) as List)
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList(growable: false);

String _rawIds(
  sqlite3.Database raw,
  String table,
  String saleId,
  String purchaseId,
) {
  final rows = raw.select(
    'SELECT id FROM $table WHERE reference_id IN (?, ?) ORDER BY id',
    <Object?>[saleId, purchaseId],
  );
  return rows.map((row) => row['id'].toString()).join(',');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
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
      expect(
        backfill.indexOf('for (var index = 0; index < _sales.length; index += 1)'),
        lessThan(
          backfill.indexOf(
            'for (var index = 0; index < _purchases.length; index += 1)',
          ),
        ),
      );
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

  test('AUX-068 failed purchase backfill rolls the staged sale snapshot back',
      () async {
    final directory = await Directory.systemTemp.createTemp('t01c-backfill-');
    addTearDown(() async {
      if (await directory.exists()) await directory.delete(recursive: true);
    });
    final file = File('${directory.path}/backfill.sqlite');
    final secureValues = <String, String>{};
    final seeded = await _seedLegacySnapshots(
      file,
      secureValues,
      failPurchaseBackfill: true,
    );
    await expectLater(
      M03Fixture.open(file: file, secureStorageValues: secureValues),
      throwsA(predicate<Object>((error) =>
          error.toString().contains('fixture purchase snapshot failure'))),
    );
    await LocalDatabaseService.resetForTesting();
    final raw = sqlite3.sqlite3.open(file.path);
    try {
      final failedSales = raw.select(
        'SELECT posted_snapshot_json FROM sales WHERE id = ?',
        <Object?>[seeded['saleId']],
      );
      final failedPurchases = raw.select(
        'SELECT posted_snapshot_json FROM purchases WHERE id = ?',
        <Object?>[seeded['purchaseId']],
      );
      expect(failedSales.single['posted_snapshot_json'], '');
      expect(failedPurchases.single['posted_snapshot_json'], '');
      final saleId = seeded['saleId']!;
      final purchaseId = seeded['purchaseId']!;
      final preStock = _preimageRows(seeded['pre_stock']!);
      final preJournal = _preimageRows(seeded['pre_journal']!);
      expect(preStock, isNotEmpty);
      expect(preJournal, isNotEmpty);
      expect(
        raw.select(
          'SELECT COUNT(*) AS row_count FROM stock_movements '
          'WHERE reference_id IN (?, ?)',
          <Object?>[saleId, purchaseId],
        ).single['row_count'],
        preStock.length,
      );
      expect(
        _rawIds(raw, 'stock_movements', saleId, purchaseId),
        preStock.map((row) => row['id'].toString()).join(','),
      );
      expect(
        raw.select(
          'SELECT COUNT(*) AS row_count FROM journal_entries '
          'WHERE reference_id IN (?, ?)',
          <Object?>[saleId, purchaseId],
        ).single['row_count'],
        preJournal.length,
      );
      expect(
        _rawIds(raw, 'journal_entries', saleId, purchaseId),
        preJournal.map((row) => row['id'].toString()).join(','),
      );
      raw.execute('DROP TRIGGER fail_purchase_snapshot_backfill');
    } finally {
      raw.dispose();
    }
    final retry = await M03Fixture.open(
      file: file,
      secureStorageValues: secureValues,
    );
    try {
      final saleSnapshot = (await retry.database.customSelect(
        'SELECT posted_snapshot_json FROM sales WHERE id = ?',
        variables: <Variable<Object>>[
          Variable<String>(seeded['saleId']!),
        ],
      ).getSingle()).read<String>('posted_snapshot_json');
      final purchaseSnapshot = (await retry.database.customSelect(
        'SELECT posted_snapshot_json FROM purchases WHERE id = ?',
        variables: <Variable<Object>>[
          Variable<String>(seeded['purchaseId']!),
        ],
      ).getSingle()).read<String>('posted_snapshot_json');
      expect(saleSnapshot, isNotEmpty);
      expect(purchaseSnapshot, isNotEmpty);
      final saleJson = jsonDecode(saleSnapshot) as Map<String, dynamic>;
      final purchaseJson = jsonDecode(purchaseSnapshot) as Map<String, dynamic>;
      expect(saleJson['documentType'], 'sale');
      expect(saleJson['documentId'], seeded['saleId']);
      expect(saleJson['legacyBackfill'], isTrue);
      final saleLines = saleJson['lines'] as List<dynamic>;
      expect(saleLines, hasLength(1));
      final saleLine = Map<String, dynamic>.from(saleLines.single as Map);
      expect(saleLine['productId'], 't01c-backfill-product');
      expect(saleLine['quantity'], 1);
      expect(saleLine['unitPrice'], 12);
      expect(saleLine['lineTotal'], 12);
      final saleTotals = Map<String, dynamic>.from(saleJson['totals'] as Map);
      expect(saleTotals['subtotal'], 12);
      expect(saleTotals['grandTotal'], 12);
      expect(saleTotals['paid'], 0);
      expect(saleTotals['remaining'], 12);
      expect(purchaseJson['documentType'], 'purchase');
      expect(purchaseJson['documentId'], seeded['purchaseId']);
      expect(purchaseJson['legacyBackfill'], isTrue);
      final purchaseLines = purchaseJson['lines'] as List<dynamic>;
      expect(purchaseLines, hasLength(1));
      final purchaseLine =
          Map<String, dynamic>.from(purchaseLines.single as Map);
      expect(purchaseLine['productId'], 't01c-backfill-product');
      expect(purchaseLine['quantity'], 2);
      expect(purchaseLine['unitPrice'], 5);
      expect(purchaseLine['lineTotal'], 10);
      final purchaseTotals =
          Map<String, dynamic>.from(purchaseJson['totals'] as Map);
      expect(purchaseTotals['subtotal'], 10);
      expect(purchaseTotals['grandTotal'], 10);
      expect(purchaseTotals['paid'], 0);
      expect(purchaseTotals['remaining'], 10);
      expect(
        retry.store.commerce.sales
            .singleWhere((row) => row.id == seeded['saleId'])
            .postedSnapshot,
        isNotNull,
      );
      expect(
        retry.store.commerce.purchases
            .singleWhere((row) => row.id == seeded['purchaseId'])
            .postedSnapshot,
        isNotNull,
      );
    } finally {
      await retry.close();
    }
  });

  test('AUX-068 retry backfills once while preserving posted document effects',
      () async {
    final directory = await Directory.systemTemp.createTemp('t01c-backfill-retry-');
    addTearDown(() async {
      if (await directory.exists()) await directory.delete(recursive: true);
    });
    final file = File('${directory.path}/backfill-retry.sqlite');
    final secureValues = <String, String>{};
    final seeded = await _seedLegacySnapshots(file, secureValues);
    final fixture = await M03Fixture.open(
      file: file,
      secureStorageValues: secureValues,
    );
    try {
    final saleId = seeded['saleId']!;
    final purchaseId = seeded['purchaseId']!;
    final recoveredSale = fixture.store.commerce.sales
        .singleWhere((row) => row.id == saleId);
    final recoveredPurchase = fixture.store.commerce.purchases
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
    final currentPreimage = <String, String>{
      'sale': await _jsonRows(
        fixture.database,
        'SELECT * FROM sales WHERE id = ?',
        <Variable<Object>>[Variable<String>(saleId)],
      ),
      'purchase': await _jsonRows(
        fixture.database,
        'SELECT * FROM purchases WHERE id = ?',
        <Variable<Object>>[Variable<String>(purchaseId)],
      ),
      'stock': await _jsonRows(
        fixture.database,
        'SELECT * FROM stock_movements WHERE reference_id IN (?, ?) ORDER BY id',
        <Variable<Object>>[Variable<String>(saleId), Variable<String>(purchaseId)],
      ),
      'journal': await _jsonRows(
        fixture.database,
        'SELECT * FROM journal_entries WHERE reference_id IN (?, ?) ORDER BY id',
        <Variable<Object>>[Variable<String>(saleId), Variable<String>(purchaseId)],
      ),
      'audit': await _jsonRows(
        fixture.database,
        'SELECT * FROM audit_logs WHERE entity_id IN (?, ?) ORDER BY id',
        <Variable<Object>>[Variable<String>(saleId), Variable<String>(purchaseId)],
      ),
    };
    for (final entry in currentPreimage.entries) {
      if (entry.key == 'sale' || entry.key == 'purchase') {
        final before = (jsonDecode(seeded['pre_${entry.key}']!) as List)
            .single as Map;
        final after = (jsonDecode(entry.value) as List).single as Map;
        expect(after..remove('posted_snapshot_json'),
            Map<String, dynamic>.from(before)..remove('posted_snapshot_json'));
      } else {
        expect(entry.value, seeded['pre_${entry.key}']);
      }
    }
    await fixture.store.runtime.ensureHeavyDataLoaded(failOnError: true);
    expect((await fixture.database.customSelect(
      'SELECT posted_snapshot_json FROM sales WHERE id = ?',
      variables: <Variable<Object>>[Variable<String>(saleId)],
    ).getSingle()).read<String>('posted_snapshot_json'), saleSnapshot);
    expect((await fixture.database.customSelect(
      'SELECT posted_snapshot_json FROM purchases WHERE id = ?',
      variables: <Variable<Object>>[Variable<String>(purchaseId)],
    ).getSingle()).read<String>('posted_snapshot_json'), purchaseSnapshot);
    } finally {
      await fixture.close();
    }
  });
}
