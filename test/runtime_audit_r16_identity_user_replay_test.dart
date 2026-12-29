import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/models/app_user.dart';
import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);
  test('SET-001 same setup intent retains exact identity and transport plus repairs interrupted transport write', () async {
    final store = await support.readyPhase5SqliteStore();
    final original = store.runtime.identity;
    final desired = original.copyWith(deviceName: 'R16 setup device', deviceToken: '');
    const stateKey = 'host_authoritative_sync_device_state_v1';
    final db = SqliteMigrationManager.database!;
    Future<List<Map<String, Object?>>> events() async =>
      (await db.customSelect("SELECT * FROM sync_events WHERE entity_type = 'app_identity'").get())
        .map((row) => row.data).toList();
    final beforeEvents = await events();
    await store.runtime.updateIdentityDuringSetup(desired);
    final identity = store.runtime.identity.toJson();
    final persisted = LocalDatabaseService.getString('app_identity_v1');
    final transport = LocalDatabaseService.getString(stateKey);
    expect(transport, isNotNull);
    await Future.wait([store.runtime.updateIdentityDuringSetup(desired),
      store.runtime.updateIdentityDuringSetup(desired)]);
    expect(store.runtime.identity.toJson(), identity);
    expect(LocalDatabaseService.getString('app_identity_v1'), persisted);
    expect(LocalDatabaseService.getString(stateKey), transport);
    expect(await events(), beforeEvents);
    await LocalDatabaseService.setString(stateKey, '');
    await store.runtime.updateIdentityDuringSetup(desired);
    expect(store.runtime.identity.toJson(), identity);
    expect(LocalDatabaseService.getString(stateKey), isNotEmpty);
    await store.runtime.reloadAllAfterDatabaseChange();
    await store.runtime.updateIdentityDuringSetup(desired);
    expect(store.runtime.identity.toJson(), identity);
    expect(await events(), beforeEvents);
  });

  test('SEC-004 same user create request is durable once with salted credential and rollback on audit failure', () async {
    final store = await support.readyPhase5SqliteStore();
    final db = SqliteMigrationManager.database!;
    const user = AppUser(id: '', username: 'r16-replay-user', fullName: 'R16 user',
      passwordHash: '', roleId: 'admin');
    Future<void> create([String password = 'R16Pass123']) =>
        store.security.addOrUpdateUser(user, password: password, createRequestId: 'r16-user-intent');
    Future<List<Map<String, Object?>>> rows(String sql) async =>
      (await db.customSelect(sql).get()).map((row) => row.data).toList();
    await db.customStatement("""
      CREATE TEMP TRIGGER r16_user_audit_fail BEFORE INSERT ON audit_logs
      WHEN NEW.entity_type = 'user' AND NEW.action = 'create'
      BEGIN SELECT RAISE(ABORT, 'r16 audit fault'); END
      """);
    try {
      await expectLater(create(), throwsA(predicate<Object>(
        (error) => error.toString().contains('r16 audit fault'))));
      expect(await rows("SELECT * FROM app_users WHERE username = 'r16-replay-user'"), isEmpty);
      expect(store.security.users.where((item) => item.username == 'r16-replay-user'), isEmpty);
    } finally {
      await db.customStatement('DROP TRIGGER r16_user_audit_fail');
    }
    await Future.wait([create(), create()]);
    final users = await rows("SELECT * FROM app_users WHERE username = 'r16-replay-user'");
    expect(users, hasLength(1));
    final id = users.single['id'];
    final events = await rows("SELECT * FROM sync_events WHERE entity_id = '$id'");
    final audit = await rows("SELECT * FROM audit_logs WHERE entity_id = '$id' AND action = 'create'");
    expect(events, hasLength(1));
    expect(audit, hasLength(1));
    await store.runtime.reloadAllAfterDatabaseChange();
    await create();
    await expectLater(create('DifferentPass123'), throwsStateError);
    expect(await rows("SELECT * FROM app_users WHERE username = 'r16-replay-user'"), users);
    expect(await rows("SELECT * FROM sync_events WHERE entity_id = '$id'"), events);
    expect(await rows("SELECT * FROM audit_logs WHERE entity_id = '$id' AND action = 'create'"), audit);
    await expectLater(store.security.addOrUpdateUser(user, password: 'R16Pass123',
      createRequestId: 'r16-new-intent'), throwsArgumentError);
  });
}
