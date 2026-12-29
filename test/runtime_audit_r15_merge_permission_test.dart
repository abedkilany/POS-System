import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';
import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);
  test('SYS-003 merge API denies missing restore permission before parsing and before state mutation', () async {
    final store = await support.readyPhase5SqliteStore();
    final db = SqliteMigrationManager.database!;
    final owner = store.security.activeUser!;
    final original = await store.recovery.exportBackupJson();
    final decoded = jsonDecode(original) as Map<String, dynamic>;
    decoded['customers'] = [
      ...(decoded['customers'] as List),
      {'id': 'r15-denied-merge', 'name': 'Denied merge', 'phone': '', 'address': ''},
    ];
    Future<Map<String, List<Map<String, Object?>>>> snapshot() async {
      final result = <String, List<Map<String, Object?>>>{};
      for (final table in ['customers', 'users', 'user_roles', 'sync_events', 'sync_queue']) {
        result[table] = (await db.customSelect('SELECT * FROM $table').get())
            .map((row) => row.data).toList();
      }
      return result;
    }
    await store.security.applySessionUser(
      activeUser: const AppUser(id: 'r15-merge-viewer', fullName: 'Viewer',
        username: 'r15-merge-viewer', passwordHash: '', roleId: 'viewer', deniedPermissions: {AppPermission.backupRestore}),
      currentRole: 'viewer', permissions: {AppPermission.backupExport},
      rememberLogin: false);
    final before = await snapshot();
    final memoryBefore = store.commerce.customers.map((item) => item.id).toList();
    await expectLater(store.recovery.mergeBackupJson(jsonEncode(decoded)), throwsA(isA<StateError>().having((error) => error.message, 'message', contains(AppPermission.backupRestore))));
    await expectLater(store.recovery.mergeBackupJson('invalid-json'), throwsStateError);
    expect(await snapshot(), before);
    expect(store.commerce.customers.map((item) => item.id).toList(), memoryBefore);
    await store.security.applySessionUser(activeUser: owner, currentRole: 'Admin',
      permissions: AppPermission.all.toSet(), rememberLogin: false);
    // Authorized caller gets to parsing; this does not assert durable merge
    // completion, which is a separate unresolved contract.
    await expectLater(store.recovery.mergeBackupJson('invalid-json'), throwsFormatException);
  });
}
