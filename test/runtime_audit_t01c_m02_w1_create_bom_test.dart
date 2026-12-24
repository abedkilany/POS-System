import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/manufacturing.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  // Static T01c witness only; execution evidence remains NOT_RUN.
  test(
    'AUD-T01C-M02-W1-MFG-001 create BOM persists the exact costed recipe',
    () async {
      final store = await support.readyPhase5SqliteStore();
      await store.catalog.addOrUpdateProduct(support.phase5Product(
        id: 'm02-w1-bom-component',
        code: 'M02-W1-BOM-COMP',
        name: 'M02 W1 BOM component',
        stock: 0,
        cost: 7,
      ));
      await store.catalog.addOrUpdateProduct(support.phase5Product(
        id: 'm02-w1-bom-output',
        code: 'M02-W1-BOM-OUTPUT',
        name: 'M02 W1 BOM output',
        stock: 0,
        cost: 0,
      ));

      final bom = await store.inventory.createBillOfMaterials(
        name: 'M02 W1 costed recipe',
        outputProductId: 'm02-w1-bom-output',
        outputQuantity: 2,
        components: const <BillOfMaterialsLine>[
          BillOfMaterialsLine(
            productId: 'm02-w1-bom-component',
            productName: 'stale fixture name',
            quantity: 3,
            unitCost: 0.01,
          ),
        ],
        notes: 'M02 W1 exact persisted recipe fixture',
      );

      expect(bom.outputProductName, 'M02 W1 BOM output');
      expect(bom.components.single.productName, 'M02 W1 BOM component');
      expect(bom.components.single.unitCost, 7);
      expect(bom.unitCost, 10.5);
      expect(
        await store.inventory.estimateBillOfMaterialsUnitCost(bom),
        10.5,
      );

      final database = SqliteMigrationManager.database!;
      final stored = await database.customSelect(
        '''
        SELECT id, name, output_product_id, output_product_name,
               output_quantity, notes
        FROM bill_of_materials WHERE id = ?
        ''',
        variables: [Variable<String>(bom.id)],
      ).getSingle();
      expect(stored.read<String>('name'), 'M02 W1 costed recipe');
      expect(stored.read<String>('output_product_id'), 'm02-w1-bom-output');
      expect(stored.read<String>('output_product_name'), 'M02 W1 BOM output');
      expect(stored.read<double>('output_quantity'), 2);
      expect(stored.read<String>('notes'), 'M02 W1 exact persisted recipe fixture');
      final storedLine = await database.customSelect(
        '''
        SELECT product_id, product_name, quantity, unit_cost
        FROM bill_of_materials_lines
        WHERE bill_of_material_id = ?
        ''',
        variables: [Variable<String>(bom.id)],
      ).getSingle();
      expect(storedLine.read<String>('product_id'), 'm02-w1-bom-component');
      expect(storedLine.read<String>('product_name'), 'M02 W1 BOM component');
      expect(storedLine.read<double>('quantity'), 3);
      expect(storedLine.read<double>('unit_cost'), 7);
    },
  );
}
