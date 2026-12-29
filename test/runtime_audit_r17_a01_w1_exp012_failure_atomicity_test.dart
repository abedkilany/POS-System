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

  test(
    'used-category archive and unused-category removal each roll back and retry atomically',
    () async {
      final fixture = await M03Fixture.open();
      addTearDown(fixture.close);
      const categoryKey = 'expense_categories_master_v1';
      const typeKey = 'expense_types_master_v1';
      const keys = <String>[categoryKey, typeKey];
      const initial = <String, String>{
        categoryKey:
            '[{"en":"Used","ar":"","archived":false},{"en":"Unused","ar":"","archived":false}]',
        typeKey:
            '{"Used":[{"en":"Travel","ar":"","archived":false}],"Unused":[{"en":"Other","ar":"","archived":false}]}',
      };
      await LocalDatabaseService.setScalarStringsAtomically(initial);
      final manager = SerializedCatalogMutationStore();

      Future<void> updateCatalog({
        required void Function(Map<String, String> catalog) edit,
      }) => manager.run<Map<String, String>, void>(
            load: () => <String, String>{
              categoryKey: LocalDatabaseService.getString(categoryKey)!,
              typeKey: LocalDatabaseService.getString(typeKey)!,
            },
            edit: edit,
            save: (_, catalog) =>
                LocalDatabaseService.setScalarStringsAtomically(catalog),
          );

      void archiveUsed(Map<String, String> catalog) {
        final categories = (jsonDecode(catalog[categoryKey]!) as List)
            .cast<Map<String, dynamic>>();
        categories.singleWhere((item) => item['en'] == 'Used')['archived'] =
            true;
        catalog[categoryKey] = jsonEncode(categories);
      }

      void deleteUnused(Map<String, String> catalog) {
        final categories = (jsonDecode(catalog[categoryKey]!) as List)
            .cast<Map<String, dynamic>>();
        categories.removeWhere((item) => item['en'] == 'Unused');
        final types = jsonDecode(catalog[typeKey]!) as Map<String, dynamic>;
        types.remove('Unused');
        catalog[categoryKey] = jsonEncode(categories);
        catalog[typeKey] = jsonEncode(types);
      }

      Future<void> failOnSecondMirror(String triggerName) async {
        await fixture.database.customStatement('''
          CREATE TEMP TRIGGER $triggerName
          BEFORE INSERT ON local_key_values
          WHEN NEW.key = '$typeKey'
          BEGIN SELECT RAISE(ABORT, 'injected category archive/remove write failure'); END
        ''');
      }

      Future<void> dropTrigger(String triggerName) =>
          fixture.database.customStatement('DROP TRIGGER $triggerName');

      final initialSettings = await _values(fixture, 'settings', keys);
      final initialMirror = await _values(fixture, 'local_key_values', keys);
      await failOnSecondMirror('r17_exp015_archive_failure');
      try {
        await expectLater(
          updateCatalog(edit: archiveUsed),
          throwsA(predicate<Object>((error) =>
              error.toString().contains('injected category archive/remove write failure'))),
        );
        expect(await _values(fixture, 'settings', keys), initialSettings);
        expect(await _values(fixture, 'local_key_values', keys), initialMirror);
        expect(LocalDatabaseService.getString(categoryKey), initial[categoryKey]);
        expect(LocalDatabaseService.getString(typeKey), initial[typeKey]);
      } finally {
        await dropTrigger('r17_exp015_archive_failure');
      }

      await updateCatalog(edit: archiveUsed);
      const afterArchive = <String, String>{
        categoryKey:
            '[{"en":"Used","ar":"","archived":true},{"en":"Unused","ar":"","archived":false}]',
        typeKey:
            '{"Used":[{"en":"Travel","ar":"","archived":false}],"Unused":[{"en":"Other","ar":"","archived":false}]}',
      };
      expect(await _values(fixture, 'settings', keys), afterArchive);
      expect(await _values(fixture, 'local_key_values', keys), afterArchive);

      final archivedSettings = await _values(fixture, 'settings', keys);
      final archivedMirror = await _values(fixture, 'local_key_values', keys);
      await failOnSecondMirror('r17_exp015_remove_failure');
      try {
        await expectLater(
          updateCatalog(edit: deleteUnused),
          throwsA(predicate<Object>((error) =>
              error.toString().contains('injected category archive/remove write failure'))),
        );
        expect(await _values(fixture, 'settings', keys), archivedSettings);
        expect(await _values(fixture, 'local_key_values', keys), archivedMirror);
        expect(
            LocalDatabaseService.getString(categoryKey), afterArchive[categoryKey]);
        expect(LocalDatabaseService.getString(typeKey), afterArchive[typeKey]);
      } finally {
        await dropTrigger('r17_exp015_remove_failure');
      }

      await updateCatalog(edit: deleteUnused);
      const afterRemoval = <String, String>{
        categoryKey: '[{"en":"Used","ar":"","archived":true}]',
        typeKey:
            '{"Used":[{"en":"Travel","ar":"","archived":false}]}',
      };
      expect(await _values(fixture, 'settings', keys), afterRemoval);
      expect(await _values(fixture, 'local_key_values', keys), afterRemoval);
      expect(LocalDatabaseService.getString(categoryKey), afterRemoval[categoryKey]);
      expect(LocalDatabaseService.getString(typeKey), afterRemoval[typeKey]);
    },
  );

  test(
    'creating an expense type rolls back both catalog mirrors and retries successfully',
    () async {
      final fixture = await M03Fixture.open();
      addTearDown(fixture.close);
      const categoryKey = 'expense_categories_master_v1';
      const typeKey = 'expense_types_master_v1';
      const keys = <String>[categoryKey, typeKey];
      const before = <String, String>{
        categoryKey: '[{"en":"Facilities","ar":"","archived":false}]',
        typeKey:
            '{"Facilities":[{"en":"Repairs","ar":"","archived":false}]}',
      };
      const after = <String, String>{
        categoryKey: '[{"en":"Facilities","ar":"","archived":false}]',
        typeKey:
            '{"Facilities":[{"en":"Repairs","ar":"","archived":false},{"en":"Emergency","ar":"","archived":false}]}',
      };
      await LocalDatabaseService.setScalarStringsAtomically(before);
      final settingsBefore = await _values(fixture, 'settings', keys);
      final mirrorBefore = await _values(fixture, 'local_key_values', keys);
      final manager = SerializedCatalogMutationStore();

      Future<void> createType() => manager.run<Map<String, String>, bool>(
            load: () => <String, String>{
              categoryKey: LocalDatabaseService.getString(categoryKey)!,
              typeKey: LocalDatabaseService.getString(typeKey)!,
            },
            edit: (catalog) {
              final types = jsonDecode(catalog[typeKey]!)
                  as Map<String, dynamic>;
              final items = (types['Facilities'] as List)
                  .cast<Map<String, dynamic>>();
              if (items.any((item) => item['en'] == 'Emergency')) return false;
              items.add(<String, dynamic>{
                'en': 'Emergency',
                'ar': '',
                'archived': false,
              });
              catalog[typeKey] = jsonEncode(types);
              return true;
            },
            save: (catalog, changed) async {
              if (changed) {
                await LocalDatabaseService.setScalarStringsAtomically(catalog);
              }
            },
          );

      await fixture.database.customStatement('''
        CREATE TEMP TRIGGER r17_exp016_type_mirror_failure
        BEFORE INSERT ON local_key_values
        WHEN NEW.key = '$typeKey'
        BEGIN SELECT RAISE(ABORT, 'injected type create companion failure'); END
      ''');
      try {
        await expectLater(
          createType(),
          throwsA(predicate<Object>((error) =>
              error.toString().contains('injected type create companion failure'))),
        );
        expect(await _values(fixture, 'settings', keys), settingsBefore);
        expect(await _values(fixture, 'local_key_values', keys), mirrorBefore);
        expect(LocalDatabaseService.getString(categoryKey), before[categoryKey]);
        expect(LocalDatabaseService.getString(typeKey), before[typeKey]);
      } finally {
        await fixture.database.customStatement(
          'DROP TRIGGER r17_exp016_type_mirror_failure',
        );
      }

      await createType();
      expect(await _values(fixture, 'settings', keys), after);
      expect(await _values(fixture, 'local_key_values', keys), after);
      expect(LocalDatabaseService.getString(categoryKey), after[categoryKey]);
      expect(LocalDatabaseService.getString(typeKey), after[typeKey]);
    },
  );

  test(
    'used-type archive and unused-type removal each roll back and retry atomically',
    () async {
      final fixture = await M03Fixture.open();
      addTearDown(fixture.close);
      const categoryKey = 'expense_categories_master_v1';
      const typeKey = 'expense_types_master_v1';
      const keys = <String>[categoryKey, typeKey];
      const initial = <String, String>{
        categoryKey: '[{"en":"Facilities","ar":"","archived":false}]',
        typeKey:
            '{"Facilities":[{"en":"Used Type","ar":"","archived":false},{"en":"Unused Type","ar":"","archived":false}]}',
      };
      await LocalDatabaseService.setScalarStringsAtomically(initial);
      final manager = SerializedCatalogMutationStore();

      Future<bool> updateType({
        required String name,
        required bool archive,
      }) => manager.run<Map<String, String>, bool>(
            load: () => <String, String>{
              categoryKey: LocalDatabaseService.getString(categoryKey)!,
              typeKey: LocalDatabaseService.getString(typeKey)!,
            },
            edit: (catalog) {
              final types = jsonDecode(catalog[typeKey]!)
                  as Map<String, dynamic>;
              final items = (types['Facilities'] as List)
                  .cast<Map<String, dynamic>>();
              final index = items.indexWhere((item) =>
                  item['en'] == name && item['archived'] != true);
              if (index < 0) return false;
              if (archive) {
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

      Future<void> failOnTypeCompanion(String triggerName) =>
          fixture.database.customStatement('''
            CREATE TEMP TRIGGER $triggerName
            BEFORE INSERT ON local_key_values
            WHEN NEW.key = '$typeKey'
            BEGIN SELECT RAISE(ABORT, 'injected expense type companion failure'); END
          ''');
      Future<void> dropTrigger(String triggerName) =>
          fixture.database.customStatement('DROP TRIGGER $triggerName');

      final initialSettings = await _values(fixture, 'settings', keys);
      final initialMirror = await _values(fixture, 'local_key_values', keys);
      await failOnTypeCompanion('r17_exp018_archive_failure');
      try {
        await expectLater(
          updateType(name: 'Used Type', archive: true),
          throwsA(predicate<Object>((error) =>
              error.toString().contains('injected expense type companion failure'))),
        );
        expect(await _values(fixture, 'settings', keys), initialSettings);
        expect(await _values(fixture, 'local_key_values', keys), initialMirror);
        expect(LocalDatabaseService.getString(categoryKey), initial[categoryKey]);
        expect(LocalDatabaseService.getString(typeKey), initial[typeKey]);
      } finally {
        await dropTrigger('r17_exp018_archive_failure');
      }

      await updateType(name: 'Used Type', archive: true);
      const afterArchive = <String, String>{
        categoryKey: '[{"en":"Facilities","ar":"","archived":false}]',
        typeKey:
            '{"Facilities":[{"en":"Used Type","ar":"","archived":true},{"en":"Unused Type","ar":"","archived":false}]}',
      };
      expect(await _values(fixture, 'settings', keys), afterArchive);
      expect(await _values(fixture, 'local_key_values', keys), afterArchive);

      final archivedSettings = await _values(fixture, 'settings', keys);
      final archivedMirror = await _values(fixture, 'local_key_values', keys);
      await failOnTypeCompanion('r17_exp018_remove_failure');
      try {
        await expectLater(
          updateType(name: 'Unused Type', archive: false),
          throwsA(predicate<Object>((error) =>
              error.toString().contains('injected expense type companion failure'))),
        );
        expect(await _values(fixture, 'settings', keys), archivedSettings);
        expect(await _values(fixture, 'local_key_values', keys), archivedMirror);
        expect(LocalDatabaseService.getString(categoryKey), afterArchive[categoryKey]);
        expect(LocalDatabaseService.getString(typeKey), afterArchive[typeKey]);
      } finally {
        await dropTrigger('r17_exp018_remove_failure');
      }

      await updateType(name: 'Unused Type', archive: false);
      const afterRemoval = <String, String>{
        categoryKey: '[{"en":"Facilities","ar":"","archived":false}]',
        typeKey:
            '{"Facilities":[{"en":"Used Type","ar":"","archived":true}]}',
      };
      expect(await _values(fixture, 'settings', keys), afterRemoval);
      expect(await _values(fixture, 'local_key_values', keys), afterRemoval);
      expect(LocalDatabaseService.getString(categoryKey), afterRemoval[categoryKey]);
      expect(LocalDatabaseService.getString(typeKey), afterRemoval[typeKey]);
    },
  );
}
