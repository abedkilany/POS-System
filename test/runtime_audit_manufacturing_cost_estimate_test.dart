import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/manufacturing.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'recipe cost estimate uses the component fallback cost and output quantity',
    () async {
      final store = await support.readyPhase5SqliteStore();
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: 'audit-mfg-estimate-raw',
          code: 'AUD-MFG-RAW',
          name: 'Raw material',
          stock: 0,
          cost: 7,
        ),
      );
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: 'audit-mfg-estimate-output',
          code: 'AUD-MFG-OUT',
          name: 'Finished item',
          stock: 0,
          cost: 0,
        ),
      );
      final draft = BillOfMaterials(
        id: 'audit-mfg-estimate-bom',
        name: 'Two finished items',
        outputProductId: 'audit-mfg-estimate-output',
        outputProductName: 'Finished item',
        outputQuantity: 2,
        components: const [
          BillOfMaterialsLine(
            productId: 'audit-mfg-estimate-raw',
            productName: 'Unresolved name',
            quantity: 3,
            unitCost: 1,
          ),
        ],
      );

      final estimate =
          await store.inventory.estimateBillOfMaterialsSnapshot(draft);

      expect(estimate.components, hasLength(1));
      expect(estimate.components.single.productName, 'Raw material');
      expect(estimate.components.single.quantity, 3);
      expect(estimate.components.single.unitCost, 7);
      expect(estimate.components.single.lineCost, 21);
      expect(estimate.unitCost, 10.5);
      expect(draft.components.single.productName, 'Unresolved name');
      expect(draft.components.single.unitCost, 1);
    },
  );
}
