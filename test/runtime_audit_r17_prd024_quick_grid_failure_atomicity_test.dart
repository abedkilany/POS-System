import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-R17-PRD024-FA-01 quick-grid preference failure preserves SQLite and visible preimages then retries',
    () async {
      await support.readyPhase5SqliteStore();
      const key = 'sale_quick_product_pages_v1';
      final slotsBefore = List<Map<String, Object?>>.generate(
        12,
        (_) => <String, Object?>{'productId': null, 'shortName': null},
      );
      final before = jsonEncode(<Map<String, Object?>>[
        <String, Object?>{'name': 'Page 1', 'slots': slotsBefore},
      ]);
      final slotsAfter = List<Map<String, Object?>>.of(slotsBefore)
        ..[0] = <String, Object?>{
          'productId': 'r17-prd024-product',
          'shortName': 'R17 Product',
        };
      final after = jsonEncode(<Map<String, Object?>>[
        <String, Object?>{'name': 'Page 1', 'slots': slotsAfter},
      ]);
      await LocalDatabaseService.setString(key, before);
      final db = SqliteMigrationManager.database!;

      Future<Map<String, List<Map<String, dynamic>>>> snapshot() async {
        final result = <String, List<Map<String, dynamic>>>{};
        for (final table in <String>[
          'settings',
          'local_key_values',
          'pending_sync_changes',
          'sync_events',
          'sync_queue',
        ]) {
          final rows = await db.customSelect('SELECT * FROM $table').get();
          final values = rows.map((row) => row.data).toList()
            ..sort((a, b) => a.toString().compareTo(b.toString()));
          result[table] = values;
        }
        return result;
      }

      final durableBefore = await snapshot();
      expect(LocalDatabaseService.getString(key), before);
      await db.customStatement('''
        CREATE TEMP TRIGGER r17_fail_quick_grid_preference
        BEFORE INSERT ON settings
        WHEN NEW.key = '$key'
        BEGIN
          SELECT RAISE(ABORT, 'injected R17 quick-grid preference failure');
        END
      ''');
      try {
        await expectLater(
          LocalDatabaseService.setString(key, after),
          throwsA(
            predicate<Object>(
              (error) => error
                  .toString()
                  .contains('injected R17 quick-grid preference failure'),
            ),
          ),
        );
      } finally {
        await db.customStatement(
          'DROP TRIGGER IF EXISTS r17_fail_quick_grid_preference',
        );
      }

      expect(await snapshot(), durableBefore);
      expect(LocalDatabaseService.getString(key), before);

      await LocalDatabaseService.setString(key, after);
      expect(LocalDatabaseService.getString(key), after);
      final persisted = await db.customSelect(
        'SELECT value FROM settings WHERE key = ?',
        variables: <Variable<Object>>[Variable<String>(key)],
      ).getSingle();
      expect(persisted.read<String>('value'), after);
      final decoded = jsonDecode(persisted.read<String>('value')) as List;
      final slots = (decoded.single as Map<String, dynamic>)['slots'] as List;
      expect(slots, hasLength(12));
      expect((slots.first as Map<String, dynamic>)['productId'],
          'r17-prd024-product');
      final durableAfterRetry = await snapshot();
      for (final table in <String>[
        'pending_sync_changes',
        'sync_events',
        'sync_queue',
      ]) {
        expect(durableAfterRetry[table], durableBefore[table]);
      }

      final source = File(
        'lib/features/products/products_page_methods_02.dart',
      ).readAsStringSync();
      final helper = source.substring(
        source.indexOf('Future<void> _addProductToQuickProducts('),
      );
      expect(helper, contains("const storageKey = 'sale_quick_product_pages_v1'"));
      expect(helper, contains('await LocalDatabaseService.setString(storageKey, jsonEncode(pages))'));
    },
  );
}
