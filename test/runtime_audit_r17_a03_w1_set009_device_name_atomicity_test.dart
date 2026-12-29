import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/sync_sqlite_store.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

Future<Map<String, Object?>> _durableIdentityState(M03Fixture fixture) async {
  final identity = await fixture.database.customSelect(
    "SELECT value FROM settings WHERE key = 'app_identity_v1'",
  ).get();
  final profile = await fixture.database.customSelect(
    "SELECT value FROM settings WHERE key = 'store_profile_v5'",
  ).get();
  return <String, Object?>{
    'identity': identity.map((row) => row.data).toList(),
    'profile': profile.map((row) => row.data).toList(),
    'syncEvents': (await fixture.database.customSelect(
      'SELECT * FROM sync_events ORDER BY id',
    ).get()).map((row) => row.data).toList(),
    'pendingChanges': (await fixture.database.customSelect(
      'SELECT * FROM pending_sync_changes ORDER BY id',
    ).get()).map((row) => row.data).toList(),
    'syncQueue': (await fixture.database.customSelect(
      'SELECT * FROM sync_queue ORDER BY id',
    ).get()).map((row) => row.data).toList(),
    'sequence': await SyncSqliteStore.readSyncSequence(fixture.database),
  };
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('SET-009 identity write failure preserves cache and durable preimages', () async {
    final fixture = await M03Fixture.open();
    final beforeIdentity = fixture.store.runtime.identity;
    final beforeProfile = fixture.store.runtime.profile.toJson();
    final beforeDurable = await _durableIdentityState(fixture);
    final beforeIdentityJson = LocalDatabaseService.getString('app_identity_v1');
    expect(beforeIdentityJson, isNotNull);

    await fixture.database.customStatement('''
      CREATE TRIGGER r17_w1_set009_identity_fail BEFORE INSERT ON settings
      WHEN NEW.key = 'app_identity_v1'
      BEGIN SELECT RAISE(ABORT, 'r17 device name persistence failure'); END
    ''');
    try {
      await expectLater(
        fixture.store.runtime.updateDeviceName('R17 attempted device name'),
        throwsA(predicate<Object>((error) =>
            error.toString().contains('r17 device name persistence failure'))),
      );
      expect(fixture.store.runtime.identity.toJson(), beforeIdentity.toJson());
      expect(fixture.store.runtime.profile.toJson(), beforeProfile);
      expect(LocalDatabaseService.getString('app_identity_v1'), beforeIdentityJson);
      expect(await _durableIdentityState(fixture), beforeDurable);
      expect(
        jsonDecode(beforeIdentityJson!)['deviceName'],
        beforeIdentity.deviceName,
      );
    } finally {
      await fixture.database.customStatement(
        'DROP TRIGGER IF EXISTS r17_w1_set009_identity_fail',
      );
    }

    final beforeOutboxFailure = await _durableIdentityState(fixture);
    final cachedBeforeOutboxFailure = fixture.store.runtime.identity.toJson();
    await fixture.database.customStatement('''
      CREATE TRIGGER r17_w1_set009_outbox_fail BEFORE INSERT ON sync_events
      WHEN NEW.entity_type = 'app_identity'
      BEGIN SELECT RAISE(ABORT, 'r17 identity outbox failure'); END
    ''');
    try {
      await expectLater(
        fixture.store.runtime.updateDeviceName('R17 outbox failure name'),
        throwsA(predicate<Object>((error) =>
            error.toString().contains('r17 identity outbox failure'))),
      );
      expect(fixture.store.runtime.identity.toJson(), cachedBeforeOutboxFailure);
      expect(fixture.store.runtime.profile.toJson(), beforeProfile);
      expect(LocalDatabaseService.getString('app_identity_v1'), beforeIdentityJson);
      expect(await _durableIdentityState(fixture), beforeOutboxFailure);
    } finally {
      await fixture.database.customStatement(
        'DROP TRIGGER IF EXISTS r17_w1_set009_outbox_fail',
      );
    }

    await fixture.store.runtime.updateDeviceName('R17 committed device name');
    expect(fixture.store.runtime.identity.deviceName, 'R17 committed device name');
    final committed = await _durableIdentityState(fixture);
    final identityRow = (committed['identity'] as List).single as Map;
    expect(jsonDecode(identityRow['value'] as String)['deviceName'],
        'R17 committed device name');
    expect((committed['syncEvents'] as List), hasLength(
      (beforeDurable['syncEvents'] as List).length + 1,
    ));
    expect((committed['pendingChanges'] as List), hasLength(
      (beforeDurable['pendingChanges'] as List).length + 1,
    ));
  });
}
