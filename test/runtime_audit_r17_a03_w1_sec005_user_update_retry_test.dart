import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test('SEC-005 same user update request commits one business event', () async {
    final store = await support.readyPhase5SqliteStore();
    final db = SqliteMigrationManager.database!;
    const created = AppUser(
      id: '', username: 'r17-edit-user', fullName: 'Before edit',
      passwordHash: '', roleId: 'admin');
    await store.security.addOrUpdateUser(
      created, password: 'R17Pass123', createRequestId: 'r17-edit-user-create');
    final user = store.security.users.singleWhere(
        (item) => item.username == 'r17-edit-user');
    final edited = user.copyWith(fullName: 'After edit');
    Future<void> replay() => store.security.addOrUpdateUser(
      edited, password: 'UpdatedPass456',
      updateRequestId: 'r17-edit-user-update');
    Future<int> count(String sql) async =>
      (await db.customSelect(sql).get()).length;

    await replay();
    final eventCount = await count(
      "SELECT * FROM sync_events WHERE entity_type = 'user' AND entity_id = '${user.id}' AND operation = 'update'");
    final auditCount = await count(
      "SELECT * FROM audit_logs WHERE entity_type = 'user' AND entity_id = '${user.id}' AND action = 'update'");
    expect(eventCount, 1);
    expect(auditCount, 1);

    // A transport retry of the same accepted intent must reuse the request
    // identity and leave both the durable sync and audit histories unchanged.
    await replay();
    expect(
      await count(
        "SELECT * FROM sync_events WHERE entity_type = 'user' AND entity_id = '${user.id}' AND operation = 'update'"),
      eventCount,
    );
    expect(
      await count(
        "SELECT * FROM audit_logs WHERE entity_type = 'user' AND entity_id = '${user.id}' AND action = 'update'"),
      auditCount,
    );

    await expectLater(
      store.security.addOrUpdateUser(
        edited.copyWith(fullName: 'Different payload'),
        password: 'UpdatedPass456',
        updateRequestId: 'r17-edit-user-update',
      ),
      throwsStateError,
    );
    expect(
      await count(
        "SELECT * FROM sync_events WHERE entity_type = 'user' AND entity_id = '${user.id}' AND operation = 'update'"),
      eventCount,
    );

    await store.runtime.prepareForShutdown();
    // The fixture retains ownership of the original store until tearDown.
    final reopened = AppStore();
    await reopened.runtime.initialize();
    await reopened.runtime.ensureHeavyDataLoaded(failOnError: true);
    await reopened.security.addOrUpdateUser(
      edited, password: 'UpdatedPass456',
      updateRequestId: 'r17-edit-user-update');
    final persisted = reopened.security.users.singleWhere((item) => item.id == user.id);
    expect(persisted.fullName, 'After edit');
    expect(persisted.passwordHash, isNot(user.passwordHash));
    expect(persisted.passwordHash, isNot('UpdatedPass456'));
    expect(await count(
      "SELECT * FROM sync_events WHERE entity_type = 'user' AND entity_id = '${user.id}' AND operation = 'update'"),
      eventCount);
    expect(await count(
      "SELECT * FROM audit_logs WHERE entity_type = 'user' AND entity_id = '${user.id}' AND action = 'update'"),
      auditCount);
    await reopened.runtime.prepareForShutdown();
    reopened.dispose();
  });
}
