import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sync_sqlite_store.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

Future<List<Map<String, Object?>>> _syncKeySnapshot(M03Fixture fixture) async {
  final rows = await fixture.database.customSelect(
    'SELECT key, value FROM local_key_values '
    'WHERE key IN (?, ?, ?) ORDER BY key',
    variables: <Variable<Object>>[
      Variable<String>(SyncSqliteStore.syncChangesKey),
      Variable<String>(SyncSqliteStore.syncQueueKey),
      Variable<String>(SyncSqliteStore.syncSequenceKey),
    ],
  ).get();
  return rows.map((row) => row.data).toList(growable: false);
}

void main() {
  testWidgets(
    'M03 actor without sync management cannot clear local pending sync changes',
    (tester) async {
      final fixture = await m03OpenWidgetFixture(tester);
      await fixture.store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm03-sync-clear-restricted',
          fullName: 'M03 restricted sync actor',
          username: 'm03-sync-clear-restricted',
          passwordHash: '',
          roleId: 'm03-sync-clear-restricted',
        ),
        currentRole: 'm03-sync-clear-restricted',
        permissions: const <String>{},
        rememberLogin: false,
      );
      final beforeKeys = await _syncKeySnapshot(fixture);
      final beforeCount = fixture.store.sync.pendingCount;
      expect(fixture.store.security.hasPermission(AppPermission.syncManage), isFalse);

      await expectLater(
        fixture.store.sync.clearLocalOnlyPendingSyncChanges(),
        throwsA(isA<StateError>()),
      );

      expect(await _syncKeySnapshot(fixture), beforeKeys);
      expect(fixture.store.sync.pendingCount, beforeCount);
    },
  );
}
