import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/utils/serialized_catalog_mutation_store.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

Future<Map<String, String>> _loadCatalog() async => <String, String>{
      'expense_categories_master_v1': LocalDatabaseService.getString(
        'expense_categories_master_v1',
      )!,
      'expense_types_master_v1': LocalDatabaseService.getString(
        'expense_types_master_v1',
      )!,
    };

Future<Map<String, String>> _readTable(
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
    'overlapping used-type archive and unused-type delete preserve both durable mutations',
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
      final manager = SerializedCatalogMutationStore();
      final firstEntered = Completer<void>();
      final releaseFirst = Completer<void>();
      var secondEntered = false;

      Future<void> archiveUsedType() => manager
          .run<Map<String, String>, void>(
            load: _loadCatalog,
            edit: (catalog) async {
              firstEntered.complete();
              await releaseFirst.future;
              final types = jsonDecode(catalog[typeKey]!)
                  as Map<String, dynamic>;
              final items = (types['Facilities'] as List)
                  .cast<Map<String, dynamic>>();
              items.singleWhere((item) => item['en'] == 'Used Type')
                  ['archived'] = true;
              catalog[typeKey] = jsonEncode(types);
            },
            save: (_, catalog) =>
                LocalDatabaseService.setScalarStringsAtomically(catalog),
          );

      Future<void> deleteUnusedType() => manager
          .run<Map<String, String>, void>(
            load: _loadCatalog,
            edit: (catalog) {
              secondEntered = true;
              final types = jsonDecode(catalog[typeKey]!)
                  as Map<String, dynamic>;
              final items = (types['Facilities'] as List)
                  .cast<Map<String, dynamic>>();
              items.removeWhere((item) => item['en'] == 'Unused Type');
              catalog[typeKey] = jsonEncode(types);
            },
            save: (_, catalog) =>
                LocalDatabaseService.setScalarStringsAtomically(catalog),
          );

      final archive = archiveUsedType();
      await firstEntered.future;
      final deletion = deleteUnusedType();
      expect(secondEntered, isFalse);
      releaseFirst.complete();
      await Future.wait<void>(<Future<void>>[archive, deletion]);

      const expected = <String, String>{
        categoryKey:
            '[{"en":"Facilities","ar":"","archived":false}]',
        typeKey:
            '{"Facilities":[{"en":"Used Type","ar":"","archived":true}]}',
      };
      expect(await _readTable(fixture, 'settings'), expected);
      expect(await _readTable(fixture, 'local_key_values'), expected);
      expect(await _loadCatalog(), expected);
    },
  );
}
