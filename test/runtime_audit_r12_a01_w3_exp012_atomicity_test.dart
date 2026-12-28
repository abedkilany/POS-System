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

  test('category and type editors share a lifecycle lock', () {
    final source =
        _source('lib/features/expenses/expenses_page_split_03.dart');
    expect(source, contains('bool _catalogManagerOpen = false;'));

    for (final manager in ['_openCategoryManager', '_openTypeManager']) {
      final start = source.indexOf('Future<void> $manager');
      final end = source.indexOf('Future<void> _open', start + 20);
      final body = source.substring(start, end < 0 ? source.length : end);
      expect(body, contains('if (_catalogManagerOpen) return;'));
      expect(body, contains('_catalogManagerOpen = true;'));
      expect(body, contains('finally {'));
      expect(body, contains('_catalogManagerOpen = false;'));
    }
  });

  test('failed category creation is rolled back after its commit attempt', () {
    final source =
        _source('lib/features/expenses/expenses_page_split_03.dart');
    final managerStart = source.indexOf('Future<void> _openCategoryManager');
    final managerEnd = source.indexOf('Future<void> _openTypeManager', managerStart);
    final manager = source.substring(managerStart, managerEnd);
    final editorStart = source.indexOf('Future<bool> _showCatalogManager');
    final editorEnd = source.indexOf('bool _nameExists', editorStart);
    final editor = source.substring(editorStart, editorEnd);

    expect(manager, contains('items: _categories'));
    expect(manager, contains('await _saveCatalog();'));
    expect(manager, contains('_categories = categoriesBefore;'));
    expect(editor, contains('items.add(added);'));
    expect(editor, contains('changed = true;'));
  });

  test('failed category rename restores category and related type mapping', () {
    final source =
        _source('lib/features/expenses/expenses_page_split_03.dart');
    final managerStart = source.indexOf('Future<void> _openCategoryManager');
    final managerEnd = source.indexOf('Future<void> _openTypeManager', managerStart);
    final manager = source.substring(managerStart, managerEnd);
    final editorStart = source.indexOf('Future<bool> _showCatalogManager');
    final editorEnd = source.indexOf('bool _nameExists', editorStart);
    final editor = source.substring(editorStart, editorEnd);

    expect(manager, contains('_typesByCategory.remove(oldName)'));
    expect(manager, contains('_typesByCategory[newName] = existingTypes'));
    expect(manager, contains('_typesByCategory = typesBefore;'));
    expect(editor, contains('items[position] = edited;'));
    expect(editor, contains('onRenamed(item.en, edited.en);'));
    expect(editor, contains('if (_nameExists(items, edited.en, except: item.en)) return;'));
  });

  test('failed category delete or archive restores its prior catalog item', () {
    final source =
        _source('lib/features/expenses/expenses_page_split_03.dart');
    final managerStart = source.indexOf('Future<void> _openCategoryManager');
    final managerEnd = source.indexOf('Future<void> _openTypeManager', managerStart);
    final manager = source.substring(managerStart, managerEnd);
    final editorStart = source.indexOf('Future<bool> _showCatalogManager');
    final editorEnd = source.indexOf('bool _nameExists', editorStart);
    final editor = source.substring(editorStart, editorEnd);

    expect(manager, contains('isUsed: (name) => widget.existingExpenses.any'));
    expect(manager, contains('_categories = categoriesBefore;'));
    expect(editor, contains('if (isUsed(item.en))'));
    expect(editor, contains('item.copyWith(archived: true)'));
    expect(editor, contains('items.removeAt(position);'));
    expect(editor, contains('changed = true;'));
  });

  test('replayed category delete is a no-op and overlapping managers are gated', () {
    final source =
        _source('lib/features/expenses/expenses_page_split_03.dart');
    final editorStart = source.indexOf('Future<bool> _showCatalogManager');
    final editorEnd = source.indexOf('bool _nameExists', editorStart);
    final editor = source.substring(editorStart, editorEnd);

    expect(editor, contains('final position = items.indexOf(item);'));
    expect(editor, contains('if (position < 0) return;'));
    expect(editor, contains('if (isUsed(item.en))'));
    expect(source, contains('if (_catalogManagerOpen) return;'));
    expect(source, contains('_catalogManagerOpen = true;'));
    expect(source, contains('_catalogManagerOpen = false;'));
  });

  test('failed expense type creation restores the selected category catalog', () {
    final source =
        _source('lib/features/expenses/expenses_page_split_03.dart');
    final managerStart = source.indexOf('Future<void> _openTypeManager');
    final managerEnd = source.indexOf('Map<String, List<_ExpenseCatalogItem>> _copyTypesByCategory', managerStart);
    final manager = source.substring(managerStart, managerEnd);
    final editorStart = source.indexOf('Future<bool> _showCatalogManager');
    final editorEnd = source.indexOf('bool _nameExists', editorStart);
    final editor = source.substring(editorStart, editorEnd);

    expect(manager, contains('final category = selectedCategory;'));
    expect(manager, contains('_typesByCategory.putIfAbsent(category'));
    expect(manager, contains('await _saveCatalog();'));
    expect(manager, contains('_typesByCategory = typesBefore;'));
    expect(manager, contains('selectedExpenseType = selectedTypeBefore;'));
    expect(editor, contains('items.add(added);'));
    expect(editor, contains('if (_nameExists(items, added.en)) return;'));
  });

  test('failed expense type rename restores its prior selection and catalog', () {
    final source =
        _source('lib/features/expenses/expenses_page_split_03.dart');
    final managerStart = source.indexOf('Future<void> _openTypeManager');
    final managerEnd = source.indexOf('Map<String, List<_ExpenseCatalogItem>> _copyTypesByCategory', managerStart);
    final manager = source.substring(managerStart, managerEnd);
    final editorStart = source.indexOf('Future<bool> _showCatalogManager');
    final editorEnd = source.indexOf('bool _nameExists', editorStart);
    final editor = source.substring(editorStart, editorEnd);

    expect(manager, contains('expense.title.trim().toLowerCase() == name.toLowerCase()'));
    expect(manager, contains('if (selectedExpenseType == oldName) selectedExpenseType = newName;'));
    expect(manager, contains('_typesByCategory = typesBefore;'));
    expect(manager, contains('selectedExpenseType = selectedTypeBefore;'));
    expect(editor, contains('items[position] = edited;'));
    expect(editor, contains('onRenamed(item.en, edited.en);'));
    expect(editor, contains('if (_nameExists(items, edited.en, except: item.en)) return;'));
  });

  test('failed expense type delete or archive restores the category types', () {
    final source =
        _source('lib/features/expenses/expenses_page_split_03.dart');
    final managerStart = source.indexOf('Future<void> _openTypeManager');
    final managerEnd = source.indexOf('Map<String, List<_ExpenseCatalogItem>> _copyTypesByCategory', managerStart);
    final manager = source.substring(managerStart, managerEnd);
    final editorStart = source.indexOf('Future<bool> _showCatalogManager');
    final editorEnd = source.indexOf('bool _nameExists', editorStart);
    final editor = source.substring(editorStart, editorEnd);

    expect(manager, contains('expense.category.trim().toLowerCase() == category.toLowerCase()'));
    expect(manager, contains('expense.title.trim().toLowerCase() == name.toLowerCase()'));
    expect(manager, contains('_typesByCategory = typesBefore;'));
    expect(editor, contains('if (isUsed(item.en))'));
    expect(editor, contains('item.copyWith(archived: true)'));
    expect(editor, contains('items.removeAt(position);'));
  });

  test('replayed expense type delete is a no-op and editors stay serialized', () {
    final source =
        _source('lib/features/expenses/expenses_page_split_03.dart');
    final editorStart = source.indexOf('Future<bool> _showCatalogManager');
    final editorEnd = source.indexOf('bool _nameExists', editorStart);
    final editor = source.substring(editorStart, editorEnd);
    final typeManagerStart = source.indexOf('Future<void> _openTypeManager');
    final typeManagerEnd = source.indexOf('Map<String, List<_ExpenseCatalogItem>> _copyTypesByCategory', typeManagerStart);
    final typeManager = source.substring(typeManagerStart, typeManagerEnd);

    expect(editor, contains('final position = items.indexOf(item);'));
    expect(editor, contains('if (position < 0) return;'));
    expect(typeManager, contains('if (_catalogManagerOpen) return;'));
    expect(typeManager, contains('_catalogManagerOpen = true;'));
    expect(typeManager, contains('finally {'));
    expect(typeManager, contains('_catalogManagerOpen = false;'));
  });
}
