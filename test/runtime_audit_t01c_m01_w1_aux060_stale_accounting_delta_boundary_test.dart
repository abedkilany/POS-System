import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/sqlite_sync_state_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/models/sync_change.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  test(
    'AUX-060.invalid_boundary stale accounting delta leaves business and sync rows unchanged',
    () async {
      final store = await support.readyPhase5SqliteStore();
      addTearDown(support.shutdownPhase5SqliteStoreForTesting);
      final identity = store.runtime.identity;
      final service = const SqliteSyncStateService();
      final database = SqliteMigrationManager.database!;
      const entityId = 'M01-W1-AUX060-STALE-DELTA';
      const settingKey = 'M01-W1-AUX060-STALE-SETTING';

      SyncChange delta({required int sequence, required String value}) {
        final timestamp = DateTime.utc(2026, 12, 25, 12, 0, sequence);
        return SyncChange(
          id: 'M01-W1-AUX060-DELTA-$sequence',
          entityType: 'cash_accounting_delta',
          entityId: entityId,
          operation: 'upsert',
          deviceId: 'M01-W1-AUX060-REMOTE',
          storeId: identity.storeId,
          branchId: identity.branchId,
          storeEpoch: identity.storeEpoch,
          sequence: sequence,
          createdAt: timestamp,
          payload: <String, dynamic>{
            'collections': <String, dynamic>{
              'accountingSettings': <Map<String, dynamic>>[
                <String, dynamic>{
                  'key': settingKey,
                  'value': value,
                  'updated_at': timestamp.toIso8601String(),
                },
              ],
            },
          },
        );
      }

      Future<Map<String, Object?>> persistedScope() async {
        final setting = await database.customSelect(
          'SELECT key, value, updated_at FROM accounting_settings WHERE key = ?',
          variables: const <Variable<Object>>[
            Variable<String>(settingKey),
          ],
        ).getSingle();
        final events = await database.customSelect(
          '''
          SELECT id, entity_type, entity_id, operation, sequence, payload_json,
                 is_synced
          FROM sync_events WHERE entity_id = ? ORDER BY sequence, id
          ''',
          variables: const <Variable<Object>>[
            Variable<String>(entityId),
          ],
        ).get();
        final pending = await database.customSelect(
          '''
          SELECT id, event_id, entity_type, entity_id, sequence
          FROM pending_sync_changes WHERE entity_id = ? ORDER BY sequence, id
          ''',
          variables: const <Variable<Object>>[
            Variable<String>(entityId),
          ],
        ).get();
        final queue = await database.customSelect(
          '''
          SELECT q.id, q.change_id, q.target, q.status, q.attempts
          FROM sync_queue q
          JOIN sync_events e ON e.id = q.change_id
          WHERE e.entity_id = ? ORDER BY q.id
          ''',
          variables: const <Variable<Object>>[
            Variable<String>(entityId),
          ],
        ).get();
        return <String, Object?>{
          'setting': setting.data,
          'events': events.map((row) => row.data).toList(growable: false),
          'pending': pending.map((row) => row.data).toList(growable: false),
          'queue': queue.map((row) => row.data).toList(growable: false),
        };
      }

      await service.applyAuthoritativeSyncChangesToSqliteTransaction(
        store,
        <SyncChange>[delta(sequence: 2, value: 'newer-value')],
        mirrorToDirect: true,
      );
      final beforeStaleDelta = await persistedScope();
      expect(beforeStaleDelta['setting'], <String, Object?>{
        'key': settingKey,
        'value': 'newer-value',
        'updated_at': DateTime.utc(2026, 12, 25, 12, 0, 2).toIso8601String(),
      });
      expect(beforeStaleDelta['events'], hasLength(1));
      expect(beforeStaleDelta['pending'], hasLength(1));
      expect(beforeStaleDelta['queue'], hasLength(1));

      await service.applyAuthoritativeSyncChangesToSqliteTransaction(
        store,
        <SyncChange>[delta(sequence: 1, value: 'stale-value')],
        mirrorToDirect: true,
      );

      expect(await persistedScope(), beforeStaleDelta);
    },
  );
}
