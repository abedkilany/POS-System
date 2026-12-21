import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/sqlite_sync_state_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/models/sync_change.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  test(
    'older accounting delta cannot overwrite a newer applied sequence',
    () async {
      final store = await support.readyPhase5SqliteStore();
      addTearDown(support.shutdownPhase5SqliteStoreForTesting);
      final identity = store.runtime.identity;
      final service = const SqliteSyncStateService();

      SyncChange delta({required int sequence, required String value}) {
        return SyncChange(
          id: 'audit-r42-accounting-$sequence',
          entityType: 'cash_accounting_delta',
          entityId: 'audit-r42-setting',
          operation: 'upsert',
          deviceId: 'AUDIT-REMOTE',
          storeId: identity.storeId,
          branchId: identity.branchId,
          storeEpoch: identity.storeEpoch,
          sequence: sequence,
          createdAt: DateTime.utc(2026, 8, 1, 12, sequence),
          payload: <String, dynamic>{
            'collections': <String, dynamic>{
              'accountingSettings': <Map<String, dynamic>>[
                <String, dynamic>{
                  'key': 'audit-r42-setting',
                  'value': value,
                  'updated_at': DateTime.utc(2026, 8, 1, 12, sequence)
                      .toIso8601String(),
                },
              ],
            },
          },
        );
      }

      await service.applyAuthoritativeSyncChangesToSqliteTransaction(
        store,
        <SyncChange>[delta(sequence: 2, value: 'newer')],
      );
      await service.applyAuthoritativeSyncChangesToSqliteTransaction(
        store,
        <SyncChange>[delta(sequence: 1, value: 'older')],
      );

      final row = await SqliteMigrationManager.database!.customSelect(
        'SELECT value FROM accounting_settings WHERE key = ?',
        variables: const <Variable<Object>>[
          Variable<String>('audit-r42-setting'),
        ],
      ).getSingle();
      expect(row.read<String>('value'), 'newer');
    },
  );
}
