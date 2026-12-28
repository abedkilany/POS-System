import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

String _source(String path) => File(path).readAsStringSync();

void main() {
  test('expense catalog commits both settings atomically', () {
    final source =
        _source('lib/features/expenses/expenses_page_split_03.dart');
    final saveStart = source.indexOf('Future<void> _saveCatalog() async');
    final saveEnd = source.indexOf('List<_ExpenseCatalogItem> get _activeCategories', saveStart);
    final saveBody = source.substring(saveStart, saveEnd);

    expect(saveBody, contains('setScalarStringsAtomically({'));
    expect(saveBody, contains('_categoriesKey:'));
    expect(saveBody, contains('_typesKey:'));
    expect(saveBody, isNot(contains('setString(')));
  });

  test('failed category and type saves restore visible dialog state', () {
    final source =
        _source('lib/features/expenses/expenses_page_split_03.dart');

    for (final manager in ['_openCategoryManager', '_openTypeManager']) {
      final start = source.indexOf('Future<void> $manager');
      final end = source.indexOf('Future<bool> _showCatalogManager', start);
      final body = source.substring(start, end);
      expect(body, contains('catch (_)'));
      expect(body, contains('_categories = categoriesBefore;'));
      expect(body, contains('_typesByCategory = typesBefore;'));
      expect(body, contains('selectedCategory = selectedCategoryBefore;'));
      expect(body, contains('selectedExpenseType = selectedTypeBefore;'));
    }
  });
}
