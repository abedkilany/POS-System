import 'package:flutter_test/flutter_test.dart';

import 'helpers/dart_library_source.dart';

String _library(String path) => readDartLibrarySource(path);

String _method(String source, String declarationPrefix) =>
    extractDartMethodSource(source, declarationPrefix);

void main() {
  test(
    'SQLite foundation retains the newest active cost row per product',
    () {
      final source = _library(
        'lib/core/storage/sqlite/ventio_drift_database_methods_01.dart',
      );
      final foundation = _method(
        source,
        'Future<void> _applyFoundationSchema()',
      );
      final normalize = _method(
        source,
        'Future<void> _normalizeProductCostRows()',
      );

      expect(foundation, contains('await _normalizeProductCostRows()'));
      expect(normalize, contains('await transaction(() async'));
      expect(normalize, contains('DELETE FROM product_costs'));
      expect(normalize, contains('WHERE deleted_at = \'\''));
      expect(normalize, contains('ROW_NUMBER() OVER'));
      expect(normalize, contains('PARTITION BY product_id'));
      expect(normalize, contains('ORDER BY updated_at DESC, id DESC'));
      expect(normalize, contains('WHERE rn > 1'));
      expect(normalize, contains('CREATE UNIQUE INDEX IF NOT EXISTS'));
      expect(normalize, contains('idx_product_costs_product_active'));
      expect(
        normalize,
        contains('WHERE deleted_at = \'\' AND trim(product_id) <> \'\''),
      );
    },
  );
}
