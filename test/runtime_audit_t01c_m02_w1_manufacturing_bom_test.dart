import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/manufacturing.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

const _rawAId = 'm02-w1-bom-raw-a';
const _rawBId = 'm02-w1-bom-raw-b';
const _finishedId = 'm02-w1-bom-finished';

Future<AppStore> _fixture() async {
  final store = await support.readyPhase5SqliteStore();
  await store.catalog.addOrUpdateProduct(support.phase5Product(
    id: _rawAId,
    code: 'M02-W1-A',
    name: 'Steel plate',
    cost: 7,
    stock: 0,
  ));
  await store.catalog.addOrUpdateProduct(support.phase5Product(
    id: _rawBId,
    code: 'M02-W1-B',
    name: 'Fastener kit',
    cost: 4,
    stock: 0,
  ));
  await store.catalog.addOrUpdateProduct(support.phase5Product(
    id: _finishedId,
    code: 'M02-W1-F',
    name: 'Assembly',
    cost: 0,
    stock: 0,
  ));
  return store;
}

Future<int> _activeBomCount(String id) async {
  final row = await SqliteMigrationManager.database!.customSelect(
    "SELECT COUNT(*) AS n FROM bill_of_materials WHERE id = ? AND deleted_at = ''",
    variables: [Variable<String>(id)],
  ).getSingle();
  return (row.read<num>('n')).toInt();
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test('M02-W1 BOM create snapshots catalog inputs and persists calculated output', () async {
    final store = await _fixture();
    final db = SqliteMigrationManager.database!;

    final bom = await store.inventory.createBillOfMaterials(
      name: '  Bracket assembly  ',
      outputProductId: _finishedId,
      outputQuantity: 2,
      notes: '  two raw inputs  ',
      components: const [
        BillOfMaterialsLine(
          productId: _rawAId,
          productName: 'caller supplied label A',
          quantity: 3,
          unitCost: 900,
        ),
        BillOfMaterialsLine(
          productId: _rawBId,
          productName: 'caller supplied label B',
          quantity: 2,
          unitCost: 800,
        ),
      ],
    );

    expect(bom.name, 'Bracket assembly');
    expect(bom.notes, 'two raw inputs');
    expect(bom.outputProductId, _finishedId);
    expect(bom.outputProductName, 'Assembly');
    expect(bom.outputQuantity, 2);
    expect(bom.components.map((line) => (line.productId, line.productName, line.quantity, line.unitCost)), [
      (_rawAId, 'Steel plate', 3.0, 7.0),
      (_rawBId, 'Fastener kit', 2.0, 4.0),
    ]);
    // 3 plates * 7 + 2 kits * 4 = 29 total, divided over 2 assemblies.
    expect(bom.unitCost, 14.5);
    expect(store.inventory.billsOfMaterials.single.id, bom.id);

    final persisted = await BusinessSqliteStore.readBillOfMaterials(db);
    final saved = persisted.singleWhere((item) => item.id == bom.id);
    expect(saved.toJson(), bom.toJson());
    expect(await _activeBomCount(bom.id), 1);
    final lines = await db.customSelect(
      '''
      SELECT product_id, product_name, quantity, unit_cost
      FROM bill_of_materials_lines
      WHERE bill_of_material_id = ? ORDER BY line_no
      ''',
      variables: [Variable<String>(bom.id)],
    ).get();
    expect(lines.map((line) => (
      line.read<String>('product_id'),
      line.read<String>('product_name'),
      line.read<double>('quantity'),
      line.read<double>('unit_cost'),
    )), [
      (_rawAId, 'Steel plate', 3.0, 7.0),
      (_rawBId, 'Fastener kit', 2.0, 4.0),
    ]);
  });

  test('M02-W1 failed BOM line write leaves no row, visible BOM, or sync event', () async {
    final store = await _fixture();
    final db = SqliteMigrationManager.database!;
    await db.customStatement('''
      CREATE TEMP TRIGGER m02_w1_abort_bom_line
      BEFORE INSERT ON bill_of_materials_lines
      BEGIN SELECT RAISE(ABORT, 'm02-w1 injected BOM line failure'); END
    ''');
    try {
      await expectLater(
        store.inventory.createBillOfMaterials(
          name: 'Failure probe',
          outputProductId: _finishedId,
          outputQuantity: 1,
          components: const [
            BillOfMaterialsLine(productId: _rawAId, productName: '', quantity: 1),
          ],
        ),
        throwsA(predicate<Object>((error) =>
            error.toString().contains('m02-w1 injected BOM line failure'))),
      );
      expect(await BusinessSqliteStore.readBillOfMaterials(db), isEmpty);
      expect(store.inventory.billsOfMaterials, isEmpty);
      expect(store.sync.changes.where((event) => event.entityType == 'bill_of_materials'), isEmpty);
      expect(await db.customSelect(
        "SELECT id FROM sync_events WHERE entity_type = 'bill_of_materials'",
      ).get(), isEmpty);
    } finally {
      await db.customStatement('DROP TRIGGER m02_w1_abort_bom_line');
    }
  });
}
