import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/app_logging_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/models/supplier.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

Supplier _supplier({required String notes}) => Supplier(
      id: 'R17-A01-W1-SUP002',
      name: 'R17 Replay Supplier',
      phone: '555-7714',
      address: 'R17 audit address',
      notes: notes,
    );

Future<Map<String, Object?>> _snapshot(String supplierId) async {
  final database = SqliteMigrationManager.database!;
  final supplier = await database.customSelect(
    'SELECT id, name, phone, address, notes, updated_at, version '
    'FROM suppliers WHERE id = ?',
    variables: <Variable<Object>>[Variable<String>(supplierId)],
  ).getSingle();
  final sync = await database.customSelect(
    '''SELECT COUNT(*) AS count FROM sync_events
       WHERE entity_type = 'supplier' AND entity_id = ?''',
    variables: <Variable<Object>>[Variable<String>(supplierId)],
  ).getSingle();
  final audit = await database.customSelect(
    '''SELECT COUNT(*) AS count FROM audit_logs
       WHERE entity_type = 'supplier' AND entity_id = ?''',
    variables: <Variable<Object>>[Variable<String>(supplierId)],
  ).getSingle();
  return <String, Object?>{
    'supplier': supplier.data,
    'syncCount': sync.read<int>('count'),
    'auditCount': audit.read<int>('count'),
  };
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'replaying the same supplier edit preserves one update and its sync/audit history',
    () async {
      final fixture = await M03Fixture.open();
      addTearDown(fixture.close);
      final supplierId = _supplier(notes: 'before').id;
      await fixture.store.commerce.addOrUpdateSupplier(
        _supplier(notes: 'before'),
      );
      await AuditLogger.flushPending();
      final edited = _supplier(notes: 'same accepted edit');
      await fixture.store.commerce.addOrUpdateSupplier(edited);
      await AuditLogger.flushPending();
      final afterFirstEdit = await _snapshot(supplierId);

      await fixture.store.commerce.addOrUpdateSupplier(edited);
      await AuditLogger.flushPending();

      expect(await _snapshot(supplierId), afterFirstEdit);
      expect(afterFirstEdit['syncCount'], 2);
      expect(afterFirstEdit['auditCount'], 2);
    },
  );

  test(
    'a distinct supplier edit remains a new durable update',
    () async {
      final fixture = await M03Fixture.open();
      addTearDown(fixture.close);
      final initial = _supplier(notes: 'before');
      await fixture.store.commerce.addOrUpdateSupplier(initial);
      await AuditLogger.flushPending();
      final firstEdit = initial.copyWith(notes: 'first edit');
      await fixture.store.commerce.addOrUpdateSupplier(firstEdit);
      await AuditLogger.flushPending();
      final beforeDifferentEdit = await _snapshot(initial.id);

      await fixture.store.commerce.addOrUpdateSupplier(
        firstEdit.copyWith(notes: 'different edit'),
      );
      await AuditLogger.flushPending();
      final afterDifferentEdit = await _snapshot(initial.id);
      final supplier = afterDifferentEdit['supplier']! as Map<String, Object?>;

      expect(afterDifferentEdit['syncCount'],
          (beforeDifferentEdit['syncCount'] as int) + 1);
      expect(afterDifferentEdit['auditCount'],
          (beforeDifferentEdit['auditCount'] as int) + 1);
      expect(supplier['notes'], 'different edit');
    },
  );
}
