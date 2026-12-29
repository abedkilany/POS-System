import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/utils/serialized_catalog_mutation_store.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

Future<Map<String, String>> _values(
  M03Fixture fixture,
  String table,
) async {
  final rows = await fixture.database.customSelect(
    "SELECT key, value FROM $table WHERE key IN (?, ?) ",
    variables: const <Variable<Object>>[
      Variable<String>('expense_categories_master_v1'),
      Variable<String>('expense_types_master_v1'),
    ],
  ).get();
  return <String, String>{
    for (final row in rows) row.read<String>('key'): row.read<String>('value'),
  };
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'overlapping used-category archive and unused-category delete preserve both durable results',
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
      final manager = SerializedCatalogMutationStore();
      final firstEntered = Completer<void>();
      final releaseFirst = Completer<void>();
      var secondEntered = false;

      Future<Map<String, String>> load() => <String, String>{
            categoryKey: LocalDatabaseService.getString(categoryKey)!,
            typeKey: LocalDatabaseService.getString(typeKey)!,
          };

      Future<void> archiveUsedCategory() => manager
          .run<Map<String, String>, void>(
            load: load,
            edit: (catalog) async {
              firstEntered.complete();
              await releaseFirst.future;
              final categories = (jsonDecode(catalog[categoryKey]!) as List)
                  .cast<Map<String, dynamic>>();
              categories.singleWhere((item) => item['en'] == 'Used')
                  ['archived'] = true;
              catalog[categoryKey] = jsonEncode(categories);
            },
            save: (_, catalog) =>
                LocalDatabaseService.setScalarStringsAtomically(catalog),
          );

      Future<void> deleteUnusedCategory() => manager
          .run<Map<String, String>, void>(
            load: load,
            edit: (catalog) {
              secondEntered = true;
              final categories = (jsonDecode(catalog[categoryKey]!) as List)
                  .cast<Map<String, dynamic>>();
              categories.removeWhere((item) => item['en'] == 'Unused');
              final types = jsonDecode(catalog[typeKey]!)
                  as Map<String, dynamic>;
              types.remove('Unused');
              catalog[categoryKey] = jsonEncode(categories);
              catalog[typeKey] = jsonEncode(types);
            },
            save: (_, catalog) =>
                LocalDatabaseService.setScalarStringsAtomically(catalog),
          );

      final archive = archiveUsedCategory();
      await firstEntered.future;
      final deletion = deleteUnusedCategory();
      expect(secondEntered, isFalse);
      releaseFirst.complete();
      await Future.wait<void>(<Future<void>>[archive, deletion]);

      const expected = <String, String>{
        categoryKey: '[{"en":"Used","ar":"","archived":true}]',
        typeKey:
            '{"Used":[{"en":"Travel","ar":"","archived":false}]}',
      };
      expect(await _values(fixture, 'settings'), expected);
      expect(await _values(fixture, 'local_key_values'), expected);
      expect(LocalDatabaseService.getString(categoryKey), expected[categoryKey]);
      expect(LocalDatabaseService.getString(typeKey), expected[typeKey]);
    },
  );
}
