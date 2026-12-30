import 'package:ventio/models/product_costing.dart';

/// Applies the production lock while allowing deterministic test stores to
/// exercise legacy costing transitions.
void enforceProductionInventoryCostingMethod(
  InventoryCostingMethod method, {
  required bool isTestStore,
}) {
  if (!isTestStore && method != InventoryCostingMethod.batch) {
    throw StateError(
      'Inventory costing is permanently locked to Unified Batch in Phase 4.',
    );
  }
}
