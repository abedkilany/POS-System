import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/models/product.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  test('AUX-004 cleanup persists expired unreferenced product removal', () async {
    final fixture = await M03Fixture.open();
    addTearDown(fixture.close);
    const expiredId = 'r10-expired-product-tombstone';
    const recentId = 'r10-recent-product-tombstone';
    final now = DateTime.now();
    Product tombstone(String id, DateTime deletedAt) => Product(
          id: id,
          name: id,
          code: id,
          price: 12,
          cost: 5,
          stock: 0,
          category: 'R10',
          deletedAt: deletedAt,
        );

    await fixture.store.catalog.addOrUpdateProduct(
      tombstone(expiredId, now.subtract(const Duration(days: 31))),
    );
    await fixture.store.catalog.addOrUpdateProduct(
      tombstone(recentId, now.subtract(const Duration(days: 2))),
    );
    await fixture.store.sync.markAllChangesSynced();

    expect(await fixture.store.sync.cleanupSoftDeletedRecords(), 1);
    expect(fixture.store.catalog.allProductsForDiagnostics.map((p) => p.id),
        isNot(contains(expiredId)));
    expect(fixture.store.catalog.allProductsForDiagnostics.map((p) => p.id),
        contains(recentId));
    final stored = await fixture.database.customSelect(
      "SELECT value FROM local_key_values WHERE key = 'products_v4'",
    ).getSingle();
    final durableProducts =
        (jsonDecode(stored.read<String>('value')) as List).cast<Map>();
    expect(durableProducts.any((row) => row['id'] == expiredId), isFalse);
    expect(durableProducts.any((row) => row['id'] == recentId), isTrue);
  });

  test('AUX-004 cleanup failure preserves runtime and durable preimages',
      () async {
    final fixture = await M03Fixture.open();
    addTearDown(fixture.close);
    const expiredId = 'r10-failed-product-tombstone';
    await fixture.store.catalog.addOrUpdateProduct(
      Product(
        id: expiredId,
        name: expiredId,
        code: expiredId,
        price: 12,
        cost: 5,
        stock: 0,
        category: 'R10',
        deletedAt: DateTime.now().subtract(const Duration(days: 31)),
      ),
    );
    await fixture.store.sync.markAllChangesSynced();
    final before = await fixture.database.customSelect(
      "SELECT value FROM local_key_values WHERE key = 'products_v4'",
    ).getSingle();
    await fixture.database.customStatement('''
      CREATE TRIGGER r10_abort_cleanup_sync_sequence
      BEFORE INSERT ON migration_meta
      WHEN NEW.key = 'sync_sequence_v1'
      BEGIN SELECT RAISE(ABORT, 'injected R10 cleanup persistence failure'); END;
    ''');

    try {
      await expectLater(
        fixture.store.sync.cleanupSoftDeletedRecords(),
        throwsA(anything),
      );
    } finally {
      await fixture.database.customStatement(
        'DROP TRIGGER IF EXISTS r10_abort_cleanup_sync_sequence',
      );
    }
    expect(fixture.store.catalog.allProductsForDiagnostics.map((p) => p.id),
        contains(expiredId));
    final afterFailure = await fixture.database.customSelect(
      "SELECT value FROM local_key_values WHERE key = 'products_v4'",
    ).getSingle();
    expect(afterFailure.read<String>('value'), before.read<String>('value'));

    expect(await fixture.store.sync.cleanupSoftDeletedRecords(), 1);
    expect(fixture.store.catalog.allProductsForDiagnostics.map((p) => p.id),
        isNot(contains(expiredId)));
    final afterRetry = await fixture.database.customSelect(
      "SELECT value FROM local_key_values WHERE key = 'products_v4'",
    ).getSingle();
    expect(
      (jsonDecode(afterRetry.read<String>('value')) as List)
          .where((row) => (row as Map)['id'] == expiredId),
      isEmpty,
    );
    await fixture.store.runtime.reloadAllAfterDatabaseChange();
    expect(fixture.store.catalog.allProductsForDiagnostics.map((p) => p.id),
        isNot(contains(expiredId)));
  });

  test('AUX-004 restart does not restore a cleaned product tombstone', () async {
    final directory = Directory.systemTemp.createTempSync('r10-cleanup-');
    final databaseFile = File('${directory.path}/cleanup.sqlite');
    var fixture = await M03Fixture.open(file: databaseFile);
    addTearDown(() async {
      await fixture.close();
      directory.deleteSync(recursive: true);
    });
    const expiredId = 'r10-reopened-product-tombstone';
    await fixture.store.catalog.addOrUpdateProduct(
      Product(
        id: expiredId,
        name: expiredId,
        code: expiredId,
        price: 12,
        cost: 5,
        stock: 0,
        category: 'R10',
        deletedAt: DateTime.now().subtract(const Duration(days: 31)),
      ),
    );
    await fixture.store.sync.markAllChangesSynced();
    expect(await fixture.store.sync.cleanupSoftDeletedRecords(), 1);
    await fixture.close();
    fixture = await M03Fixture.open(file: databaseFile);
    expect(fixture.store.catalog.allProductsForDiagnostics.map((p) => p.id),
        isNot(contains(expiredId)));
  });

  test('AUX-004 overlapping cleanup removes a tombstone only once', () async {
    final fixture = await M03Fixture.open();
    addTearDown(fixture.close);
    const expiredId = 'r10-overlap-product-tombstone';
    await fixture.store.catalog.addOrUpdateProduct(
      Product(
        id: expiredId,
        name: expiredId,
        code: expiredId,
        price: 12,
        cost: 5,
        stock: 0,
        category: 'R10',
        deletedAt: DateTime.now().subtract(const Duration(days: 31)),
      ),
    );
    await fixture.store.sync.markAllChangesSynced();

    final results = await Future.wait(<Future<int>>[
      fixture.store.sync.cleanupSoftDeletedRecords(),
      fixture.store.sync.cleanupSoftDeletedRecords(),
    ]);
    expect(results.reduce((total, removed) => total + removed), 1);
    expect(fixture.store.catalog.allProductsForDiagnostics.map((p) => p.id),
        isNot(contains(expiredId)));
  });
}
