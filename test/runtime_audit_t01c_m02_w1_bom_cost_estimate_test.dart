import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/manufacturing.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  // Static T01c witness only; execution evidence remains NOT_RUN.
  test(
    'AUD-T01C-M02-W1-MFG-004 recipe estimate uses current component cost',
    () async {
      final store = await support.readyPhase5SqliteStore();
      final component = support.phase5Product(
        id: 'm02-w1-estimate-component',
        code: 'M02-W1-EST-COMP',
        name: 'M02 W1 estimate component',
        stock: 0,
        cost: 4,
      );
      await store.catalog.addOrUpdateProduct(component);
      await store.catalog.addOrUpdateProduct(support.phase5Product(
        id: 'm02-w1-estimate-output',
        code: 'M02-W1-EST-OUTPUT',
        name: 'M02 W1 estimate output',
        stock: 0,
        cost: 0,
      ));
      final bom = await store.inventory.createBillOfMaterials(
        name: 'M02 W1 estimate recipe',
        outputProductId: 'm02-w1-estimate-output',
        outputQuantity: 2,
        components: const <BillOfMaterialsLine>[
          BillOfMaterialsLine(
            productId: 'm02-w1-estimate-component',
            productName: '',
            quantity: 3,
            unitCost: 0,
          ),
        ],
      );
      expect(bom.components.single.unitCost, 4);

      await store.catalog.addOrUpdateProduct(component.copyWith(cost: 7));
      final estimate = await store.inventory.estimateBillOfMaterialsSnapshot(bom);

      expect(estimate.components.single.productName, 'M02 W1 estimate component');
      expect(estimate.components.single.quantity, 3);
      expect(estimate.components.single.unitCost, 7);
      // 3 components × $7 each / 2 output units = $10.50 per output unit.
      expect(estimate.unitCost, 10.5);
      expect(bom.components.single.unitCost, 4);
    },
  );
}
