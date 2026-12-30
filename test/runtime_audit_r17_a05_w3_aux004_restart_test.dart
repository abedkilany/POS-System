import 'dart:io';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/models/app_identity.dart';
import 'package:ventio/models/product.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

const _eligible = 'aux004-restart-eligible';
const _pending = 'aux004-restart-pending';
const _live = 'aux004-restart-live';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('AUX-004 SQLite reopen retains only the pending tombstone and live rows',
      () async {
    final directory = await Directory.systemTemp.createTemp('t01c-aux004-');
    addTearDown(() async => directory.delete(recursive: true));
    final file = File('${directory.path}/business.sqlite');
    final secureValues = <String, String>{};
    var fixture = await M03Fixture.open(
      file: file,
      syncMode: SyncMode.directConnected,
      secureStorageValues: secureValues,
    );
    final initialDb = fixture.database;
    final store = fixture.store;
    for (final id in [_eligible, _pending, _live]) {
      await store.catalog.addOrUpdateProduct(Product(
        id: id,
        code: id,
        name: id,
        price: 4,
        cost: 2,
        stock: 0,
        category: 'Tombstone restart fixture',
      ));
    }
    await store.catalog.deleteProduct(_eligible);
    await store.sync.markAcknowledged(
      store.sync.changes.where((row) => row.entityId == _eligible).map((row) => row.id),
    );
    await store.catalog.deleteProduct(_pending);
    final pendingDelete = store.sync.changes.singleWhere(
      (row) => row.entityId == _pending && row.operation == 'delete',
    );
    expect(
      store.sync.pendingQueue.any((row) => row.changeId == pendingDelete.id),
      isTrue,
    );
    await initialDb.customStatement(
      'INSERT INTO product_sale_units (id, product_id) VALUES (?, ?), (?, ?)',
      <Object?>['eligible-unit', _eligible, 'pending-unit', _pending],
    );

    Future<List<Map<String, Object?>>> readRows() async =>
        (await fixture.database.customSelect(
          'SELECT id, deleted_at FROM products WHERE id IN (?, ?, ?) ORDER BY id',
          variables: const <Variable<Object>>[
            Variable<String>(_eligible),
            Variable<String>(_pending),
            Variable<String>(_live),
          ],
        ).get()).map((row) => row.data).toList();

    Future<List<Map<String, Object?>>> readUnits() async =>
        (await fixture.database.customSelect(
          "SELECT id, product_id FROM product_sale_units "
          "WHERE id IN ('eligible-unit', 'pending-unit') ORDER BY id",
        ).get()).map((row) => row.data).toList();

    final before = await readRows();
    expect(before, hasLength(3));
    final expected = before.where((row) => row['id'] != _eligible).toList();
    final units = await readUnits();
    expect(units, hasLength(2));
    final expectedUnits =
        units.where((row) => row['product_id'] == _pending).toList();

    expect(await store.sync.cleanupSoftDeletedRecords(retention: Duration.zero), 1);
    expect(await readRows(), expected);
    expect(await readUnits(), expectedUnits);
    await fixture.close();

    fixture = await M03Fixture.open(
      file: file,
      syncMode: SyncMode.directConnected,
      secureStorageValues: secureValues,
    );
    expect(identical(fixture.database, initialDb), isFalse);
    expect(await readRows(), expected);
    expect(await readUnits(), expectedUnits);

    final cache = fixture.store.catalog.allProductsForDiagnostics
        .where((item) => [_eligible, _pending, _live].contains(item.id))
        .toList();
    expect(cache.map((item) => item.id), unorderedEquals([_pending, _live]));
    expect(cache.singleWhere((item) => item.id == _pending).isDeleted, isTrue);
    expect(cache.singleWhere((item) => item.id == _live).isDeleted, isFalse);
  });
}
