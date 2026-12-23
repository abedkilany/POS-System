import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/manufacturing.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test('M02 recipe edit reads the current catalog cost into the manufacturing recipe', () async {
    final store = await support.readyPhase5SqliteStore();
    const componentId = 'm02-w2-catalog-component';
    const outputId = 'm02-w2-catalog-output';
    await store.catalog.addOrUpdateProduct(support.phase5Product(
      id: componentId,
      code: 'M02-W2-COMPONENT',
      name: 'Catalog component',
      stock: 0,
      cost: 7,
    ));
    await store.catalog.addOrUpdateProduct(support.phase5Product(
      id: outputId,
      code: 'M02-W2-OUTPUT',
      name: 'Catalog output',
      stock: 0,
      cost: 0,
    ));
    final recipe = await store.inventory.createBillOfMaterials(
      name: 'Catalog sourced recipe',
      outputProductId: outputId,
      outputQuantity: 2,
      components: const [
        BillOfMaterialsLine(
          productId: componentId,
          productName: 'Caller supplied label',
          quantity: 3,
          unitCost: 999,
        ),
      ],
    );

    await store.catalog.addOrUpdateProduct(support.phase5Product(
      id: componentId,
      code: 'M02-W2-COMPONENT',
      name: 'Catalog component',
      stock: 0,
      cost: 11,
    ));
    final updated = await store.inventory.updateBillOfMaterials(
      id: recipe.id,
      name: recipe.name,
      outputProductId: outputId,
      outputQuantity: 2,
      components: const [
        BillOfMaterialsLine(
          productId: componentId,
          productName: 'Stale caller label',
          quantity: 3,
          unitCost: 1,
        ),
      ],
    );

    expect(updated.components.single.productName, 'Catalog component');
    expect(updated.components.single.unitCost, 11);
    expect(updated.unitCost, 16.5);
    final db = SqliteMigrationManager.database!;
    final row = await db.customSelect(
      '''
      SELECT component.product_id, component.product_name, component.unit_cost,
             component.quantity, bom.output_quantity
      FROM bill_of_materials_lines component
      JOIN bill_of_materials bom ON bom.id = component.bill_of_material_id
      WHERE component.bill_of_material_id = ?
      ''',
      variables: [Variable<String>(recipe.id)],
    ).getSingle();
    expect(row.read<String>('product_id'), componentId);
    expect(row.read<String>('product_name'), 'Catalog component');
    expect(row.read<double>('unit_cost'), 11);
    expect(row.read<double>('quantity'), 3);
    expect(row.read<double>('output_quantity'), 2);
  });
}
