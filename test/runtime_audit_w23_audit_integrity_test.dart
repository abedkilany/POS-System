import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/app_logging_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';

void main() {
  setUp(() async {
    final database = VentioDriftDatabase(NativeDatabase.memory());
    await database.initializeFoundation();
    SqliteMigrationManager.attachDatabaseOverride(database);
  });

  tearDown(() async {
    await AuditLogger.flushPending();
    await SqliteMigrationManager.shutdown();
  });

  test('audit integrity verification reports the persisted signed chain',
      () async {
    await AuditLogger.record(
      entityType: 'audit_fixture',
      entityId: 'W23-ENTITY-1',
      action: 'create',
      summary: 'first isolated diagnostic event',
      storeId: 'ST-W23-A',
    );
    await AuditLogger.record(
      entityType: 'audit_fixture',
      entityId: 'W23-ENTITY-2',
      action: 'update',
      summary: 'second isolated diagnostic event',
      storeId: 'ST-W23-A',
    );

    final result = await AuditLogger.verifyIntegrity();

    expect(result.ok, isTrue);
    expect(result.checkedRows, 2);
    expect(result.firstInvalidId, isEmpty);
    expect(result.message, 'Audit hash chain is valid.');
  });

  test('repeating integrity verification leaves diagnostic records unchanged',
      () async {
    await AuditLogger.record(
      entityType: 'audit_fixture',
      entityId: 'W23-REPLAY-1',
      action: 'create',
      summary: 'replay fixture event',
      storeId: 'ST-W23-A',
    );
    final before = (await AuditLogger.fetch())
        .map((record) => record.toJson())
        .toList(growable: false);

    final first = await AuditLogger.verifyIntegrity();
    final second = await AuditLogger.verifyIntegrity();
    final after = (await AuditLogger.fetch())
        .map((record) => record.toJson())
        .toList(growable: false);

    expect(first.ok, isTrue);
    expect(second.ok, isTrue);
    expect(first.checkedRows, 1);
    expect(second.checkedRows, 1);
    expect(after, before);
  });
}
