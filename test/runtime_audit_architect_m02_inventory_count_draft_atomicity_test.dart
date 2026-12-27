import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/inventory_count.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

const _productId = 'm02-count-draft-product';
const _fault = 'm02 inventory count child insert fault';

const _effectTables = <String>[
  'stock_movements',
  'journal_entries',
  'accounting_audit_log',
  'sync_events',
  'pending_sync_changes',
  'sync_queue',
];

Future<Map<String, List<Map<String, Object?>>>> _snapshot(
  VentioDriftDatabase db,
  List<String> tables,
) async {
  final result = <String, List<Map<String, Object?>>>{};
  for (final table in tables) {
    result[table] = (await db.customSelect('SELECT * FROM $table ORDER BY rowid')
            .get())
        .map((row) => Map<String, Object?>.from(row.data))
        .toList();
  }
  return result;
}

Future<AppStore> _ready() async {
  final store = await support.readyPhase5SqliteStore();
  await store.catalog.addOrUpdateProduct(support.phase5Product(
    id: _productId,
    code: 'M02-DRAFT',
    name: 'M02 draft count product',
    stock: 0,
    cost: 4,
  ));
  expect(store.inventory.inventoryCountSessions.where((s) => s.isOpen), isEmpty);
  return store;
}

Future<InventoryCountSession> _create(AppStore store) =>
    store.inventory.createInventoryCountSession(notes: 'M02 draft');

InventoryCountSession _local(AppStore store, String id) =>
    store.inventory.inventoryCountSessions.singleWhere((s) => s.id == id);

Future<InventoryCountSession> _durable(
  VentioDriftDatabase db,
  String id,
) async =>
    (await BusinessSqliteStore.readInventoryCounts(db))
        .singleWhere((s) => s.id == id);

InventoryCountLine _line(InventoryCountSession session) =>
    session.lines.singleWhere((line) => line.productId == _productId);

Future<void> _count(AppStore store, String id, double qty) =>
    store.inventory.countInventoryLine(
      sessionId: id,
      productId: _productId,
      countedQty: qty,
      note: 'M02 quantity',
    );

Future<void> _expectAtomicFailure(
  AppStore store,
  VentioDriftDatabase db,
  Future<void> Function() operation,
) async {
  const tables = <String>[
    'inventory_counts',
    'inventory_count_lines',
    ..._effectTables,
  ];
  final before = await _snapshot(db, tables);
  final localBefore =
      store.inventory.inventoryCountSessions.map((s) => s.toJson()).toList();
  final revisionBefore = store.inventory.revision;
  var notifications = 0;
  void listener() {
    notifications++;
  }
  store.addListener(listener);
  await db.customStatement("""
    CREATE TRIGGER m02_inventory_count_child_fault
    BEFORE INSERT ON inventory_count_lines
    WHEN NEW.product_id = '$_productId'
    BEGIN SELECT RAISE(ABORT, '$_fault'); END
  """);
  try {
    await expectLater(
      operation(),
      throwsA(predicate<Object>((e) => e.toString().contains(_fault))),
    );
    expect(await _snapshot(db, tables), equals(before));
    expect(
      store.inventory.inventoryCountSessions.map((s) => s.toJson()).toList(),
      equals(localBefore),
    );
    expect(store.inventory.revision, revisionBefore);
    expect(notifications, 0);
  } finally {
    store.removeListener(listener);
    await db.customStatement('DROP TRIGGER m02_inventory_count_child_fault');
  }
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test('AUD-T01C-ARCH-M02-INV012-CONCURRENT-CREATE', () async {
    final store = await _ready();
    final db = SqliteMigrationManager.database!;
    final effects = await _snapshot(db, _effectTables);
    final ids = <String>[];
    final errors = <Object>[];
    Future<void> attempt() async {
      try {
        ids.add((await _create(store)).id);
      } catch (error) {
        errors.add(error);
      }
    }

    await Future.wait<void>([attempt(), attempt()]);
    expect(ids, hasLength(1));
    expect(errors, hasLength(1));
    expect(errors.single, isA<StateError>());
    expect(
      store.inventory.inventoryCountSessions.where((s) => s.isOpen).map((s) => s.id),
      [ids.single],
    );
    expect(
      (await BusinessSqliteStore.readInventoryCounts(db))
          .where((s) => s.isOpen)
          .map((s) => s.id),
      [ids.single],
    );
    expect(_line(await _durable(db, ids.single)).isCounted, isFalse);
    expect(await _snapshot(db, _effectTables), effects);
  });

  test('AUD-T01C-ARCH-M02-INV012-ATOMIC-CREATE', () async {
    final store = await _ready();
    final db = SqliteMigrationManager.database!;
    final effects = await _snapshot(db, _effectTables);
    await _expectAtomicFailure(store, db, () async {
      await _create(store);
    });
    final created = await _create(store);
    expect(_local(store, created.id).isOpen, isTrue);
    expect((await _durable(db, created.id)).isOpen, isTrue);
    expect(_line(await _durable(db, created.id)).isCounted, isFalse);
    expect(await _snapshot(db, _effectTables), effects);
  });

  test('AUD-T01C-ARCH-M02-INV013-ATOMIC-COUNT', () async {
    final store = await _ready();
    final db = SqliteMigrationManager.database!;
    final id = (await _create(store)).id;
    final effects = await _snapshot(db, _effectTables);
    await _expectAtomicFailure(store, db, () => _count(store, id, 6));
    await _count(store, id, 6);
    for (final session in [_local(store, id), await _durable(db, id)]) {
      expect(_line(session).countedQty, 6);
      expect(_line(session).note, 'M02 quantity');
    }
    expect(await _snapshot(db, _effectTables), effects);
  });

  test('AUD-T01C-ARCH-M02-INV014-ATOMIC-RESET', () async {
    final store = await _ready();
    final db = SqliteMigrationManager.database!;
    final id = (await _create(store)).id;
    await _count(store, id, 5);
    final effects = await _snapshot(db, _effectTables);
    Future<void> reset() => store.inventory.resetInventoryCountLine(
          sessionId: id,
          productId: _productId,
        );
    await _expectAtomicFailure(store, db, reset);
    await reset();
    for (final session in [_local(store, id), await _durable(db, id)]) {
      expect(_line(session).isCounted, isFalse);
      expect(_line(session).countedQty, isNull);
    }
    expect(await _snapshot(db, _effectTables), effects);
  });

  test('AUD-T01C-ARCH-M02-INV017-ATOMIC-CANCEL', () async {
    final store = await _ready();
    final db = SqliteMigrationManager.database!;
    final id = (await _create(store)).id;
    await _count(store, id, 5);
    final effects = await _snapshot(db, _effectTables);
    Future<void> cancel() => store.inventory.cancelInventoryCount(id);
    await _expectAtomicFailure(store, db, cancel);
    await cancel();
    for (final session in [_local(store, id), await _durable(db, id)]) {
      expect(session.status, 'cancelled');
      expect(_line(session).countedQty, 5);
    }
    expect(await _snapshot(db, _effectTables), effects);
  });
}
