import 'package:drift/drift.dart' hide isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/localized_domain_exception.dart';
import 'package:ventio/core/services/batch_inventory_service.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';
import 'package:ventio/models/inventory_batch.dart';
import 'package:ventio/models/product.dart';

final _date = DateTime.utc(2026, 8, 20);

class _Fixture {
  _Fixture(this.db, this.product) : service = BatchInventoryService(db);
  final VentioDriftDatabase db;
  final Product product;
  final BatchInventoryService service;

  static Future<_Fixture> create({bool expiry = false}) async {
    final db = VentioDriftDatabase(NativeDatabase.memory());
    await db.initializeFoundation();
    addTearDown(db.close);
    final product = Product(id: 'audit-product', name: 'Audit product',
      code: 'AUD-P', price: 10, cost: 4, stock: 0, category: 'Test',
      trackStock: true, expiryTrackingEnabled: expiry, storeId: 'store-1',
      branchId: 'main', createdAt: _date, updatedAt: _date);
    await BusinessSqliteStore.upsertEntityPayloads(db,
      BusinessSqliteStore.productsKey, <Map<String, dynamic>>[product.toJson()]);
    return _Fixture(db, product);
  }

  Future<BatchAllocation> receive(String id, double quantity, double cost,
      DateTime received, {DateTime? expiry}) => db.transaction(() =>
    service.addUnifiedBatchStockInTransaction(product: product, warehouseId: 'main',
      batchId: id, quantity: quantity, unitCost: cost, sourceType: 'purchase',
      sourceId: 'purchase-$id', sourceLineId: 'line-$id', receivedAt: received,
      expirationDate: expiry, storeId: 'store-1', branchId: 'main', deviceId: 'device-1'));

  Future<UnifiedBatchCostPreview> preview(double quantity, {bool provisional = false}) =>
    service.previewUnifiedAllocationInTransaction(product: product, warehouseId: 'main',
      quantity: quantity, movementDate: _date, storeId: 'store-1',
      includeProvisionalShortage: provisional);

  Future<List<BatchAllocation>> allocate(double quantity, bool allow) =>
    db.transaction(() => service.allocateUnifiedInTransaction(product: product,
      warehouseId: 'main', quantity: quantity, movementDate: _date,
      storeId: 'store-1', branchId: 'main', deviceId: 'device-1',
      allowNegativeStock: allow));

  Future<double> balance(String batch) async {
    final row = await db.customSelect(
      'SELECT quantity FROM inventory_batch_balances WHERE batch_id = ? AND warehouse_id = ?',
      variables: <Variable<Object>>[Variable<String>(batch), const Variable<String>('main')]
    ).getSingle();
    return (row.data['quantity'] as num).toDouble();
  }
}

Future<void> _receivePair(_Fixture f) async {
  await f.receive('old', 2, 3, DateTime.utc(2026, 8, 1));
  await f.receive('new', 4, 7, DateTime.utc(2026, 8, 10));
}

void main() {
  for (final allow in <bool>[false, true]) {
    for (final row in <List<double>>[
      // quantity, physical quantity, shortage, physical cost
      [0, 0, 0, 0], [1, 1, 0, 3], [2, 2, 0, 6],
      [3, 3, 0, 13], [6, 6, 0, 34], [7, 6, 1, 34],
    ]) {
      test('batch preview qty=${row[0]} allow=$allow', () async {
        final f = await _Fixture.create();
        await _receivePair(f);
        final preview = await f.preview(row[0]);
        expect(preview.physicalQuantity, closeTo(row[1], 0.000001));
        expect(preview.shortageQuantity, closeTo(row[2], 0.000001));
        expect(preview.totalCost, closeTo(row[3], 0.000001));
        expect(preview.usesProvisionalCost, isFalse);
        expect(await f.balance('old'), 2);
        expect(await f.balance('new'), 4);
      });
    }
    test('exact stock allocation and restoration allow=$allow', () async {
      final f = await _Fixture.create();
      await _receivePair(f);
      final allocations = await f.allocate(3, allow);
      expect(allocations.map((a) => a.batchId).toList(), ['old', 'new']);
      expect(allocations.map((a) => a.quantity).toList(), [2, 1]);
      expect(allocations.map((a) => a.unitCost).toList(), [3, 7]);
      expect(allocations.fold<double>(0, (v, a) => v + a.quantity * a.unitCost), 13);
      expect(await f.balance('old'), 0);
      expect(await f.balance('new'), 3);
      await f.db.transaction(() => f.service.restoreUnifiedInTransaction(
        product: f.product, warehouseId: 'main', allocations: allocations,
        restoredAt: _date, storeId: 'store-1', branchId: 'main', deviceId: 'device-1'));
      expect(await f.balance('old'), 2);
      expect(await f.balance('new'), 4);
    });
  }

  test('denied shortage rolls back all earlier batch consumption', () async {
    final f = await _Fixture.create();
    await _receivePair(f);
    await expectLater(f.allocate(7, false), throwsA(isA<LocalizedDomainException>()));
    expect(await f.balance('old'), 2);
    expect(await f.balance('new'), 4);
    final deficits = await f.db.customSelect('SELECT COUNT(*) AS n FROM inventory_stock_deficits').getSingle();
    expect((deficits.data['n'] as num).toInt(), 0);
  });

  test('allowed shortage tracks deficit and incoming stock settles it first', () async {
    final f = await _Fixture.create();
    await _receivePair(f);
    final allocations = await f.allocate(7, true);
    expect(allocations.take(2).map((a) => a.batchId).toList(), ['old', 'new']);
    expect(BatchInventoryService.isDeficitBatchId(allocations.last.batchId), isTrue);
    expect(allocations.last.quantity, 1);
    await f.receive('incoming', 3, 7, _date);
    expect(await f.balance('incoming'), 2);
    final deficit = await f.db.customSelect(
      "SELECT quantity_open, status FROM inventory_stock_deficits WHERE product_id = 'audit-product'"
    ).getSingle();
    expect((deficit.data['quantity_open'] as num).toDouble(), 0);
    expect(deficit.data['status'], 'resolved');
  });

  test('transfer requires physical stock even when negative sales are allowed', () async {
    final f = await _Fixture.create();
    await _receivePair(f);
    await expectLater(f.db.transaction(() => f.service.transferUnifiedInTransaction(
      product: f.product, fromWarehouseId: 'main', toWarehouseId: 'other',
      quantity: 7, transferredAt: _date, storeId: 'store-1', branchId: 'main',
      deviceId: 'device-1', allowNegativeStock: true)),
      throwsA(isA<LocalizedDomainException>()));
    expect(await f.balance('old'), 2);
    expect(await f.balance('new'), 4);
    final row = await f.db.customSelect(
      "SELECT COUNT(*) AS n FROM inventory_batch_balances WHERE warehouse_id = 'other'"
    ).getSingle();
    expect((row.data['n'] as num).toInt(), 0);
  });

  test('expiry allocation follows expiry date and excludes expired stock', () async {
    final f = await _Fixture.create(expiry: true);
    await f.receive('expired', 2, 1, DateTime.utc(2026, 8, 1),
      expiry: DateTime.utc(2026, 8, 19));
    await f.receive('later-expiry', 2, 9, DateTime.utc(2026, 8, 2),
      expiry: DateTime.utc(2026, 9, 1));
    await f.receive('earlier-expiry', 2, 5, DateTime.utc(2026, 8, 10),
      expiry: DateTime.utc(2026, 8, 21));
    final preview = await f.preview(3);
    expect(preview.totalCost, 19);
    final allocations = await f.allocate(3, false);
    expect(allocations.map((a) => a.batchId).toList(), ['earlier-expiry', 'later-expiry']);
    expect(await f.balance('expired'), 2);
    expect(await f.balance('earlier-expiry'), 0);
    expect(await f.balance('later-expiry'), 1);
  });

  test('duplicate purchase line does not duplicate stock', () async {
    final f = await _Fixture.create();
    await f.receive('same', 2, 3, _date);
    await f.receive('same', 2, 3, _date);
    expect(await f.balance('same'), 2);
  });

  test('failed outer transaction rolls back allocation', () async {
    final f = await _Fixture.create();
    await _receivePair(f);
    await expectLater(f.db.transaction(() async {
      await f.service.allocateUnifiedInTransaction(product: f.product,
        warehouseId: 'main', quantity: 3, movementDate: _date,
        storeId: 'store-1', deviceId: 'device-1');
      throw StateError('injected failure');
    }), throwsStateError);
    expect(await f.balance('old'), 2);
    expect(await f.balance('new'), 4);
  });
}
