import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/utils/serialized_catalog_mutation_store.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

Future<Map<String, String>> _currentCatalog() async => <String, String>{
      'expense_categories_master_v1': LocalDatabaseService.getString(
        'expense_categories_master_v1',
      )!,
      'expense_types_master_v1': LocalDatabaseService.getString(
        'expense_types_master_v1',
      )!,
    };

Future<Map<String, String>> _tableCatalog(
  M03Fixture fixture,
  String table,
) async {
  final rows = await fixture.database.customSelect(
    "SELECT key, value FROM $table "
    "WHERE key IN ('expense_categories_master_v1', 'expense_types_master_v1')",
  ).get();
  return <String, String>{
    for (final row in rows) row.read<String>('key'): row.read<String>('value'),
  };
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'replaying used-category archive and unused-category removal performs no extra catalog writes',
    () async {
      final fixture = await M03Fixture.open();
      addTearDown(fixture.close);
      const categoryKey = 'expense_categories_master_v1';
      const typeKey = 'expense_types_master_v1';
      const initial = <String, String>{
        categoryKey:
            '[{"en":"Used","ar":"","archived":false},{"en":"Unused","ar":"","archived":false}]',
        typeKey:
            '{"Used":[{"en":"Travel","ar":"","archived":false}],"Unused":[{"en":"Other","ar":"","archived":false}]}',
      };
      await LocalDatabaseService.setScalarStringsAtomically(initial);
      await fixture.database.customStatement('''
        CREATE TEMP TABLE r17_exp015_write_counts (
          key TEXT PRIMARY KEY NOT NULL,
          count INTEGER NOT NULL
        )
      ''');
      await fixture.database.customStatement('''
        CREATE TEMP TRIGGER r17_exp015_catalog_write_count
        AFTER INSERT ON local_key_values
        WHEN NEW.key IN ('$categoryKey', '$typeKey')
        BEGIN
          INSERT INTO r17_exp015_write_counts (key, count)
          VALUES (NEW.key, 1)
          ON CONFLICT(key) DO UPDATE SET count = count + 1;
        END
      ''');

      final manager = SerializedCatalogMutationStore();
      Future<bool> mutateCategory(String name) =>
          manager.run<Map<String, String>, bool>(
            load: _currentCatalog,
            edit: (catalog) {
              final categories = (jsonDecode(catalog[categoryKey]!) as List)
                  .cast<Map<String, dynamic>>();
              final index = categories.indexWhere((item) =>
                  item['en'] == name && item['archived'] != true);
              if (index < 0) return false;
              final types =
                  jsonDecode(catalog[typeKey]!) as Map<String, dynamic>;
              if (name == 'Used') {
                categories[index]['archived'] = true;
              } else {
                categories.removeAt(index);
                types.remove(name);
              }
              catalog[categoryKey] = jsonEncode(categories);
              catalog[typeKey] = jsonEncode(types);
              return true;
            },
            save: (catalog, changed) async {
              if (changed) {
                await LocalDatabaseService.setScalarStringsAtomically(catalog);
              }
            },
          );

      expect(await mutateCategory('Used'), isTrue);
      expect(await mutateCategory('Unused'), isTrue);
      final writesAfterFirstActions = await fixture.database.customSelect(
        'SELECT key, count FROM r17_exp015_write_counts ORDER BY key',
      ).get();
      expect(writesAfterFirstActions, hasLength(2));
      expect(writesAfterFirstActions.every((row) => row.read<int>('count') == 2),
          isTrue);
      final durableAfterFirstActions = await _currentCatalog();
      final settingsAfterFirstActions = await _tableCatalog(fixture, 'settings');
      final mirrorAfterFirstActions =
          await _tableCatalog(fixture, 'local_key_values');

      expect(await mutateCategory('Used'), isFalse);
      expect(await mutateCategory('Unused'), isFalse);
      final writesAfterReplay = await fixture.database.customSelect(
        'SELECT key, count FROM r17_exp015_write_counts ORDER BY key',
      ).get();
      expect(writesAfterReplay, hasLength(2));
      expect(writesAfterReplay.every((row) => row.read<int>('count') == 2),
          isTrue);
      expect(await _currentCatalog(), durableAfterFirstActions);
      expect(await _tableCatalog(fixture, 'settings'), settingsAfterFirstActions);
      expect(await _tableCatalog(fixture, 'local_key_values'),
          mirrorAfterFirstActions);
      expect(await LocalDatabaseService.getString(categoryKey),
          durableAfterFirstActions[categoryKey]);
      expect(await LocalDatabaseService.getString(typeKey),
          durableAfterFirstActions[typeKey]);
    },
  );

  test(
    'replaying used-type archive and unused-type removal performs no extra catalog writes',
    () async {
      final fixture = await M03Fixture.open();
      addTearDown(fixture.close);
      const categoryKey = 'expense_categories_master_v1';
      const typeKey = 'expense_types_master_v1';
      const initial = <String, String>{
        categoryKey:
            '[{"en":"Facilities","ar":"","archived":false}]',
        typeKey:
            '{"Facilities":[{"en":"Used Type","ar":"","archived":false},{"en":"Unused Type","ar":"","archived":false}]}',
      };
      await LocalDatabaseService.setScalarStringsAtomically(initial);
      await fixture.database.customStatement('''
        CREATE TEMP TABLE r17_exp018_write_counts (
          key TEXT PRIMARY KEY NOT NULL,
          count INTEGER NOT NULL
        )
      ''');
      await fixture.database.customStatement('''
        CREATE TEMP TRIGGER r17_exp018_catalog_write_count
        AFTER INSERT ON local_key_values
        WHEN NEW.key IN ('$categoryKey', '$typeKey')
        BEGIN
          INSERT INTO r17_exp018_write_counts (key, count)
          VALUES (NEW.key, 1)
          ON CONFLICT(key) DO UPDATE SET count = count + 1;
        END
      ''');

      final manager = SerializedCatalogMutationStore();
      Future<bool> mutateType(String name) =>
          manager.run<Map<String, String>, bool>(
            load: _currentCatalog,
            edit: (catalog) {
              final types = jsonDecode(catalog[typeKey]!)
                  as Map<String, dynamic>;
              final items = (types['Facilities'] as List)
                  .cast<Map<String, dynamic>>();
              final index = items.indexWhere((item) =>
                  item['en'] == name && item['archived'] != true);
              if (index < 0) return false;
              if (name == 'Used Type') {
                items[index]['archived'] = true;
              } else {
                items.removeAt(index);
              }
              catalog[typeKey] = jsonEncode(types);
              return true;
            },
            save: (catalog, changed) async {
              if (changed) {
                await LocalDatabaseService.setScalarStringsAtomically(catalog);
              }
            },
          );

      expect(await mutateType('Used Type'), isTrue);
      expect(await mutateType('Unused Type'), isTrue);
      final writesAfterFirstActions = await fixture.database.customSelect(
        'SELECT key, count FROM r17_exp018_write_counts ORDER BY key',
      ).get();
      expect(writesAfterFirstActions, hasLength(2));
      expect(writesAfterFirstActions.every((row) => row.read<int>('count') == 2),
          isTrue);
      final durableAfterFirstActions = await _currentCatalog();
      final settingsAfterFirstActions = await _tableCatalog(fixture, 'settings');
      final mirrorAfterFirstActions =
          await _tableCatalog(fixture, 'local_key_values');

      expect(await mutateType('Used Type'), isFalse);
      expect(await mutateType('Unused Type'), isFalse);
      final writesAfterReplay = await fixture.database.customSelect(
        'SELECT key, count FROM r17_exp018_write_counts ORDER BY key',
      ).get();
      expect(writesAfterReplay, hasLength(2));
      expect(writesAfterReplay.every((row) => row.read<int>('count') == 2),
          isTrue);
      expect(await _currentCatalog(), durableAfterFirstActions);
      expect(await _tableCatalog(fixture, 'settings'), settingsAfterFirstActions);
      expect(await _tableCatalog(fixture, 'local_key_values'),
          mirrorAfterFirstActions);
    },
  );
}
