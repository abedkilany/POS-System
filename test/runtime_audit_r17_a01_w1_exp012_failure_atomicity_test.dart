import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/utils/serialized_catalog_mutation_store.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

Future<Map<String, String>> _values(
  M03Fixture fixture,
  String table,
  List<String> keys,
) async {
  final rows = await fixture.database.customSelect(
    'SELECT key, value FROM $table WHERE key IN (?, ?)',
    variables: <Variable<Object>>[
      Variable<String>(keys[0]),
      Variable<String>(keys[1]),
    ],
  ).get();
  return <String, String>{
    for (final row in rows) row.read<String>('key'): row.read<String>('value'),
  };
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'expense category and type catalogs roll back both SQLite mirrors on a late write failure and retry',
    () async {
      final fixture = await M03Fixture.open();
      addTearDown(fixture.close);
      const categoryKey = 'expense_categories_master_v1';
      const typeKey = 'expense_types_master_v1';
      const keys = <String>[categoryKey, typeKey];
      const before = <String, String>{
        categoryKey: '[{"en":"Utilities","ar":""}]',
        typeKey: '{"Utilities":[{"en":"Electricity","ar":""}]}',
      };
      const after = <String, String>{
        categoryKey:
            '[{"en":"Utilities","ar":""},{"en":"R17 Facility","ar":""}]',
        typeKey:
            '{"Utilities":[{"en":"Electricity","ar":""},{"en":"R17 Repair","ar":""}]}',
      };
      await LocalDatabaseService.setScalarStringsAtomically(before);
      final settingsBefore = await _values(fixture, 'settings', keys);
      final mirrorBefore = await _values(fixture, 'local_key_values', keys);
      final manager = SerializedCatalogMutationStore();
      Future<void> saveCatalog(Map<String, String> updated) => manager
          .run<Map<String, String>, void>(
            load: () => <String, String>{
              categoryKey: LocalDatabaseService.getString(categoryKey)!,
              typeKey: LocalDatabaseService.getString(typeKey)!,
            },
            edit: (current) {
              current.addAll(updated);
            },
            save: (_, current) =>
                LocalDatabaseService.setScalarStringsAtomically(current),
          );

      await fixture.database.customStatement('''
        CREATE TEMP TRIGGER r17_exp012_type_mirror_failure
        BEFORE INSERT ON local_key_values
        WHEN NEW.key = '$typeKey'
        BEGIN SELECT RAISE(ABORT, 'injected second catalog mirror failure'); END
      ''');
      try {
        await expectLater(
          saveCatalog(after),
          throwsA(predicate<Object>((error) =>
              error.toString().contains('injected second catalog mirror failure'))),
        );
        expect(await _values(fixture, 'settings', keys), settingsBefore);
        expect(await _values(fixture, 'local_key_values', keys), mirrorBefore);
        expect(LocalDatabaseService.getString(categoryKey), before[categoryKey]);
        expect(LocalDatabaseService.getString(typeKey), before[typeKey]);
      } finally {
        await fixture.database.customStatement(
          'DROP TRIGGER r17_exp012_type_mirror_failure',
        );
      }

      await saveCatalog(after);
      expect(await _values(fixture, 'settings', keys), after);
      expect(await _values(fixture, 'local_key_values', keys), after);
      expect(LocalDatabaseService.getString(categoryKey), after[categoryKey]);
      expect(LocalDatabaseService.getString(typeKey), after[typeKey]);
    },
  );

  test(
    'creating a category is atomic with its expense type catalog mirror',
    () async {
      final fixture = await M03Fixture.open();
      addTearDown(fixture.close);
      const categoryKey = 'expense_categories_master_v1';
      const typeKey = 'expense_types_master_v1';
      const keys = <String>[categoryKey, typeKey];
      const before = <String, String>{
        categoryKey: '[{"en":"Utilities","ar":""}]',
        typeKey: '{"Utilities":[{"en":"Electricity","ar":""}]}',
      };
      await LocalDatabaseService.setScalarStringsAtomically(before);
      final settingsBefore = await _values(fixture, 'settings', keys);
      final mirrorBefore = await _values(fixture, 'local_key_values', keys);
      final manager = SerializedCatalogMutationStore();

      Future<void> createCategory(String name) =>
          manager.run<Map<String, String>, void>(
            load: () => <String, String>{
              categoryKey: LocalDatabaseService.getString(categoryKey)!,
              typeKey: LocalDatabaseService.getString(typeKey)!,
            },
            edit: (current) {
              final categories = (jsonDecode(current[categoryKey]!) as List)
                  .cast<Map<String, dynamic>>();
              categories.add(<String, dynamic>{'en': name, 'ar': ''});
              current[categoryKey] = jsonEncode(categories);
            },
            save: (_, current) =>
                LocalDatabaseService.setScalarStringsAtomically(current),
          );

      await fixture.database.customStatement('''
        CREATE TEMP TRIGGER r17_exp013_type_mirror_failure
        BEFORE INSERT ON local_key_values
        WHEN NEW.key = '$typeKey'
        BEGIN SELECT RAISE(ABORT, 'injected category companion write failure'); END
      ''');
      try {
        await expectLater(
          createCategory('R17 Facility'),
          throwsA(predicate<Object>((error) =>
              error.toString().contains('injected category companion write failure'))),
        );
        expect(await _values(fixture, 'settings', keys), settingsBefore);
        expect(await _values(fixture, 'local_key_values', keys), mirrorBefore);
        expect(LocalDatabaseService.getString(categoryKey), before[categoryKey]);
        expect(LocalDatabaseService.getString(typeKey), before[typeKey]);
      } finally {
        await fixture.database.customStatement(
          'DROP TRIGGER r17_exp013_type_mirror_failure',
        );
      }

      await createCategory('R17 Facility');
      expect(
        jsonDecode(LocalDatabaseService.getString(categoryKey)!) as List,
        <Map<String, dynamic>>[
          <String, dynamic>{'en': 'Utilities', 'ar': ''},
          <String, dynamic>{'en': 'R17 Facility', 'ar': ''},
        ],
      );
      expect(await _values(fixture, 'settings', keys),
          <String, String>{categoryKey: LocalDatabaseService.getString(categoryKey)!, typeKey: before[typeKey]!});
      expect(await _values(fixture, 'local_key_values', keys),
          <String, String>{categoryKey: LocalDatabaseService.getString(categoryKey)!, typeKey: before[typeKey]!});
    },
  );

  test(
    'editing a category and moving its types rolls back on a late companion write failure',
    () async {
      final fixture = await M03Fixture.open();
      addTearDown(fixture.close);
      const categoryKey = 'expense_categories_master_v1';
      const typeKey = 'expense_types_master_v1';
      const keys = <String>[categoryKey, typeKey];
      const before = <String, String>{
        categoryKey: '[{"en":"Utilities","ar":""}]',
        typeKey: '{"Utilities":[{"en":"Electricity","ar":""}]}',
      };
      const after = <String, String>{
        categoryKey: '[{"en":"Facilities","ar":""}]',
        typeKey: '{"Facilities":[{"en":"Electricity","ar":""}]}',
      };
      await LocalDatabaseService.setScalarStringsAtomically(before);
      final settingsBefore = await _values(fixture, 'settings', keys);
      final mirrorBefore = await _values(fixture, 'local_key_values', keys);
      final manager = SerializedCatalogMutationStore();

      Future<void> editCategory() => manager.run<Map<String, String>, void>(
            load: () => <String, String>{
              categoryKey: LocalDatabaseService.getString(categoryKey)!,
              typeKey: LocalDatabaseService.getString(typeKey)!,
            },
            edit: (current) {
              final categories = (jsonDecode(current[categoryKey]!) as List)
                  .cast<Map<String, dynamic>>();
              categories.single['en'] = 'Facilities';
              current[categoryKey] = jsonEncode(categories);
              final types = jsonDecode(current[typeKey]!)
                  as Map<String, dynamic>;
              types['Facilities'] = types.remove('Utilities');
              current[typeKey] = jsonEncode(types);
            },
            save: (_, current) =>
                LocalDatabaseService.setScalarStringsAtomically(current),
          );

      await fixture.database.customStatement('''
        CREATE TEMP TRIGGER r17_exp014_type_mirror_failure
        BEFORE INSERT ON local_key_values
        WHEN NEW.key = '$typeKey'
        BEGIN SELECT RAISE(ABORT, 'injected category edit companion failure'); END
      ''');
      try {
        await expectLater(
          editCategory(),
          throwsA(predicate<Object>((error) =>
              error.toString().contains('injected category edit companion failure'))),
        );
        expect(await _values(fixture, 'settings', keys), settingsBefore);
        expect(await _values(fixture, 'local_key_values', keys), mirrorBefore);
        expect(LocalDatabaseService.getString(categoryKey), before[categoryKey]);
        expect(LocalDatabaseService.getString(typeKey), before[typeKey]);
      } finally {
        await fixture.database.customStatement(
          'DROP TRIGGER r17_exp014_type_mirror_failure',
        );
      }

      await editCategory();
      expect(await _values(fixture, 'settings', keys), after);
      expect(await _values(fixture, 'local_key_values', keys), after);
      expect(LocalDatabaseService.getString(categoryKey), after[categoryKey]);
      expect(LocalDatabaseService.getString(typeKey), after[typeKey]);
    },
  );
}
