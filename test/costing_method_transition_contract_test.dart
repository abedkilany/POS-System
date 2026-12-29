import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'helpers/app_store_source.dart';
import 'helpers/dart_library_source.dart';

void main() {
  final store = readAppStoreImplementationSource();
  final model = File('lib/models/product_costing.dart').readAsStringSync();
  final integrity = readDartLibrarySource(
      'lib/core/services/accounting_production_integrity_service.dart');
  final closure =
      File('lib/core/services/unified_batch_phase4_closure_service.dart')
          .readAsStringSync();

  test('Phase 4 locks production costing to Unified Batch', () {
    expect(store, contains('InventoryCostingMethod.batch;'));
    expect(store,
        contains('Inventory costing is permanently locked to Unified Batch'));
    expect(closure, contains("VALUES (?, 'batch', ?)"));
    expect(integrity, contains('inventory_costing_not_unified_batch'));
  });

  test(
    'AUD-T01C-R17-INV003-BOUNDARY production port rejects non-batch methods before loading or mutation',
    () {
      final setter = extractDartMethod(
        store,
        'Future<void> setInventoryCostingMethod(',
      );
      final guardIndex =
          setter.indexOf('method != InventoryCostingMethod.batch');
      expect(guardIndex, greaterThanOrEqualTo(0));
      expect(
        setter,
        contains('throw StateError('),
      );
      expect(
        guardIndex,
        lessThan(setter.indexOf('final effectiveMethod =')),
      );
      expect(
        guardIndex,
        lessThan(setter.indexOf('await _ensureProductCostsLoaded()')),
      );

      final settings =
          File('lib/features/settings/settings_page_sections.dart')
              .readAsStringSync();
      expect(settings, contains('trailing: const Icon(Icons.lock_outline)'));
    },
  );

  test('legacy costing codes remain readable for historical documents', () {
    expect(model, contains("case 'fifo':"));
    expect(model, contains("case 'weighted_average':"));
    expect(model, contains("case 'last_purchase_cost':"));
    expect(model, contains("case 'unified_batch':"));
  });

  test('legacy cost layers are historical evidence, not valuation truth', () {
    expect(closure, contains("'unified_batch_legacy_cost_layers_mode'"));
    expect(closure, contains("'read_only'"));
    expect(integrity, contains('legacy_cost_layer_post_phase4_write'));
    expect(integrity, contains('SUM(bb.quantity * b.unit_cost)'));
  });
}
