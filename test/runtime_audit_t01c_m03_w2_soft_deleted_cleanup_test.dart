import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/models/product.dart';
import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  test('AUX-004 cleanup removes expired unreferenced product tombstones', () async {
    final fixture = await M03Fixture.open();
    final expiredId = 'm03-expired-tombstone';
    final recentId = 'm03-recent-tombstone';
    final now = DateTime.now();

    Product tombstone(String id, DateTime deletedAt) => Product(
          id: id,
          name: id,
          code: id,
          price: 12,
          cost: 5,
          stock: 0,
          category: 'M03',
          deletedAt: deletedAt,
        );

    await fixture.store.catalog.addOrUpdateProduct(
      tombstone(expiredId, now.subtract(const Duration(days: 31))),
    );
    await fixture.store.catalog.addOrUpdateProduct(
      tombstone(recentId, now.subtract(const Duration(days: 2))),
    );
    await fixture.store.sync.markAllChangesSynced();

    final removed = await fixture.store.sync.cleanupSoftDeletedRecords();
    expect(removed, 1);
    expect(fixture.store.catalog.allProductsForDiagnostics.map((p) => p.id),
        isNot(contains(expiredId)));
    expect(fixture.store.catalog.allProductsForDiagnostics.map((p) => p.id),
        contains(recentId));

    final stored = await fixture.database
        .customSelect(
          "SELECT value FROM local_key_values WHERE key = 'products_v4'",
        )
        .getSingle();
    final durableProducts =
        (jsonDecode(stored.read<String>('value')) as List).cast<Map>();
    expect(durableProducts.any((row) => row['id'] == expiredId), isTrue,
        reason: 'Cleanup writes sync state only; the business key remains stale.');
  });

  test('AUX-004 cleanup protects tombstones until their sync is acknowledged',
      () async {
    final fixture = await M03Fixture.open();
    const productId = 'm03-pending-expired-tombstone';
    await fixture.store.catalog.addOrUpdateProduct(
      Product(
        id: productId,
        name: productId,
        code: productId,
        price: 12,
        cost: 5,
        stock: 0,
        category: 'M03',
        deletedAt: DateTime.now().subtract(const Duration(days: 31)),
      ),
    );

    expect(await fixture.store.sync.cleanupSoftDeletedRecords(), 0);
    expect(fixture.store.catalog.allProductsForDiagnostics.map((p) => p.id),
        contains(productId));
    await fixture.store.sync.markAllChangesSynced();
    expect(await fixture.store.sync.cleanupSoftDeletedRecords(), 1);
    expect(fixture.store.catalog.allProductsForDiagnostics.map((p) => p.id),
        isNot(contains(productId)));
  });

  test('AUX-004 cleanup retains tombstones referenced by inventory movements',
      () async {
    final fixture = await M03Fixture.open();
    const productId = 'm03-referenced-expired-tombstone';
    await fixture.store.catalog.addOrUpdateProduct(
      Product(
        id: productId,
        name: productId,
        code: productId,
        price: 12,
        cost: 5,
        stock: 1,
        category: 'M03',
        deletedAt: DateTime.now().subtract(const Duration(days: 31)),
      ),
    );
    await fixture.store.sync.markAllChangesSynced();

    expect(await fixture.store.sync.cleanupSoftDeletedRecords(), 0);
    expect(fixture.store.catalog.allProductsForDiagnostics.map((p) => p.id),
        contains(productId));
  });

  test('AUX-004 persistence failure splits memory from durable product state',
      () async {
    final fixture = await M03Fixture.open();
    const expiredId = 'm03-failed-persist-expired-tombstone';
    await fixture.store.catalog.addOrUpdateProduct(
      Product(
        id: expiredId,
        name: expiredId,
        code: expiredId,
        price: 12,
        cost: 5,
        stock: 0,
        category: 'M03',
        deletedAt: DateTime.now().subtract(const Duration(days: 31)),
      ),
    );
    await fixture.store.sync.markAllChangesSynced();
    await fixture.database.customStatement('''
      CREATE TRIGGER m03_abort_cleanup_sync_sequence
      BEFORE INSERT ON migration_meta
      WHEN NEW.key = 'sync_sequence_v1'
      BEGIN
        SELECT RAISE(ABORT, 'injected cleanup persistence failure');
      END;
    ''');

    await expectLater(
      fixture.store.sync.cleanupSoftDeletedRecords(),
      throwsA(anything),
    );
    expect(fixture.store.catalog.allProductsForDiagnostics.map((p) => p.id),
        isNot(contains(expiredId)));
    final stored = await fixture.database
        .customSelect(
          "SELECT value FROM local_key_values WHERE key = 'products_v4'",
        )
        .getSingle();
    final durableProducts =
        (jsonDecode(stored.read<String>('value')) as List).cast<Map>();
    expect(durableProducts.any((row) => row['id'] == expiredId), isTrue);
  });

  test('AUX-004 cleanup state is reconstructed from durable tombstones', () async {
    final directory = Directory.systemTemp.createTempSync(
      'm03-w2-cleanup-restart-',
    );
    final databaseFile = File('${directory.path}/cleanup.sqlite');
    var fixture = await M03Fixture.open(file: databaseFile);
    addTearDown(() async {
      await fixture.close();
      directory.deleteSync(recursive: true);
    });
    const expiredId = 'm03-reopened-expired-tombstone';
    await fixture.store.catalog.addOrUpdateProduct(
      Product(
        id: expiredId,
        name: expiredId,
        code: expiredId,
        price: 12,
        cost: 5,
        stock: 0,
        category: 'M03',
        deletedAt: DateTime.now().subtract(const Duration(days: 31)),
      ),
    );
    await fixture.store.sync.markAllChangesSynced();
    expect(await fixture.store.sync.cleanupSoftDeletedRecords(), 1);
    expect(fixture.store.catalog.allProductsForDiagnostics.map((p) => p.id),
        isNot(contains(expiredId)));

    await fixture.close();
    fixture = await M03Fixture.open(file: databaseFile);
    expect(fixture.store.catalog.allProductsForDiagnostics.map((p) => p.id),
        contains(expiredId));
  });

  test('AUX-004 cleanup honors the retention cutoff on both sides', () async {
    final fixture = await M03Fixture.open();
    const expiredId = 'm03-cutoff-expired-tombstone';
    const retainedId = 'm03-cutoff-retained-tombstone';
    final now = DateTime.now();
    for (final product in <Product>[
      Product(
        id: expiredId,
        name: expiredId,
        code: expiredId,
        price: 12,
        cost: 5,
        stock: 0,
        category: 'M03',
        deletedAt: now.subtract(const Duration(days: 30, seconds: 2)),
      ),
      Product(
        id: retainedId,
        name: retainedId,
        code: retainedId,
        price: 12,
        cost: 5,
        stock: 0,
        category: 'M03',
        deletedAt: now.subtract(const Duration(days: 30)).add(
          const Duration(seconds: 2),
        ),
      ),
    ]) {
      await fixture.store.catalog.addOrUpdateProduct(product);
    }
    await fixture.store.sync.markAllChangesSynced();

    expect(await fixture.store.sync.cleanupSoftDeletedRecords(), 1);
    final remainingIds =
        fixture.store.catalog.allProductsForDiagnostics.map((p) => p.id);
    expect(remainingIds, isNot(contains(expiredId)));
    expect(remainingIds, contains(retainedId));
  });

  test('AUX-004 overlapping cleanup calls remove a tombstone once', () async {
    final fixture = await M03Fixture.open();
    const expiredId = 'm03-concurrent-expired-tombstone';
    await fixture.store.catalog.addOrUpdateProduct(
      Product(
        id: expiredId,
        name: expiredId,
        code: expiredId,
        price: 12,
        cost: 5,
        stock: 0,
        category: 'M03',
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
    expect(await fixture.store.sync.cleanupSoftDeletedRecords(), 0,
        reason: 'Replaying cleanup cannot remove the same in-memory tombstone twice.');
  });
}
