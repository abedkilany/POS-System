import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/inventory_costing_method_policy.dart';
import 'package:ventio/models/product_costing.dart';

void main() {
  test(
    'AUD-T01C-R18-A05-INV003-INVALID-BOUNDARY production rejects legacy costing before mutation',
    () {
      expect(
        () => enforceProductionInventoryCostingMethod(
          InventoryCostingMethod.fifo,
          isTestStore: false,
        ),
        throwsA(
          isA<StateError>().having(
            (error) => error.message,
            'message',
            contains('permanently locked to Unified Batch'),
          ),
        ),
      );

      expect(
        () => enforceProductionInventoryCostingMethod(
          InventoryCostingMethod.batch,
          isTestStore: false,
        ),
        returnsNormally,
      );
      expect(
        () => enforceProductionInventoryCostingMethod(
          InventoryCostingMethod.fifo,
          isTestStore: true,
        ),
        returnsNormally,
      );
    },
  );
}
