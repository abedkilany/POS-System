import 'dart:io';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/app_logging_service.dart';
import 'package:ventio/core/services/sync_diagnostics_log.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/features/suppliers/suppliers_page.dart';
import 'package:ventio/models/app_identity.dart';
import 'package:ventio/models/supplier.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

// Authoring witness only. Execution remains NOT_RUN for central review.
Supplier _supplier(String id, String name, {String notes = 'initial note'}) =>
    Supplier(
      id: id,
      name: name,
      nameEn: name,
      nameAr: '',
      phone: '555-8802',
      address: 'A02 supplier trace fixture',
      notes: notes,
    );

Future<Map<String, Object?>> _snapshot(String supplierId) async {
  final database = SqliteMigrationManager.database!;
  final supplier = await database.customSelect(
    'SELECT id, name, name_en, name_ar, phone, address, notes, updated_at, version '
    'FROM suppliers WHERE id = ?',
    variables: <Variable<Object>>[Variable<String>(supplierId)],
  ).getSingle();
  final sync = await database.customSelect(
    "SELECT COUNT(*) AS n FROM sync_events WHERE entity_type = 'supplier' AND entity_id = ?",
    variables: <Variable<Object>>[Variable<String>(supplierId)],
  ).getSingle();
  final audits = await database.customSelect(
    "SELECT COUNT(*) AS n FROM audit_logs WHERE entity_type = 'supplier' AND entity_id = ?",
    variables: <Variable<Object>>[Variable<String>(supplierId)],
  ).getSingle();
  return <String, Object?>{
    'supplier': supplier.data,
    'syncCount': sync.read<int>('n'),
    'auditCount': audits.read<int>('n'),
  };
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('same supplier edit replay after SQLite reopen and overlap is a no-op, while a distinct edit writes once', () async {
    final directory = await Directory.systemTemp.createTemp('a02_supplier_replay_');
    addTearDown(() => directory.delete(recursive: true));
    final file = File('${directory.path}/supplier.sqlite');

    final first = await M03Fixture.open(file: file);
    const supplierId = 'A02-T01C-SUP-002';
    await first.store.commerce.addOrUpdateSupplier(
      _supplier(supplierId, 'A02 first name', notes: 'before'),
    );
    await first.store.commerce.addOrUpdateSupplier(
      _supplier(supplierId, 'A02 committed name', notes: 'same accepted edit'),
    );
    await AuditLogger.flushPending();
    final committed = await _snapshot(supplierId);
    await first.close();

    final reopened = await M03Fixture.open(file: file);
    addTearDown(reopened.close);
    final persisted = reopened.store.commerce.suppliers
        .singleWhere((supplier) => supplier.id == supplierId);
    await Future.wait<void>(<Future<void>>[
      reopened.store.commerce.addOrUpdateSupplier(persisted),
      reopened.store.commerce.addOrUpdateSupplier(persisted),
    ]);
    await AuditLogger.flushPending();
    expect(await _snapshot(supplierId), committed,
        reason: 'same business fields after a fresh store open must not update version, sync, or audit');

    await reopened.store.commerce.addOrUpdateSupplier(
      persisted.copyWith(notes: 'deliberate later edit'),
    );
    await AuditLogger.flushPending();
    final later = await _snapshot(supplierId);
    final row = later['supplier']! as Map<String, Object?>;
    expect(row['notes'], 'deliberate later edit');
    expect(later['syncCount'], (committed['syncCount'] as int) + 1);
    expect(later['auditCount'], (committed['auditCount'] as int) + 1);
  });

  testWidgets('Direct supplier trace dialog only shows the selected supplier operation', (tester) async {
    final fixture = (await tester.runAsync<M03Fixture>(
      () => M03Fixture.open(syncMode: SyncMode.directConnected),
    ))!;
    addTearDown(fixture.close);
    m03UseWideView(tester);
    const firstId = 'A02-T01C-DIRECT-FIRST';
    const secondId = 'A02-T01C-DIRECT-SECOND';
    await fixture.store.commerce.addOrUpdateSupplier(
      _supplier(firstId, 'A02 direct first'),
    );
    await fixture.store.commerce.addOrUpdateSupplier(
      _supplier(secondId, 'A02 direct second'),
    );
    SyncDiagnosticsLog.clear();
    SyncDiagnosticsLog.add(
      '[SYNC_TRACE] entity=supplier entityId=$firstId op=update',
    );
    SyncDiagnosticsLog.add(
      '[SYNC_TRACE] entity=supplier entityId=$secondId op=update',
    );
    SyncDiagnosticsLog.add(
      '[SYNC_TRACE] entity=supplier entityId=unrelated-supplier op=update',
    );
    await tester.pumpWidget(m03App(SuppliersPage(store: fixture.store)));
    await tester.pumpAndSettle();
    final pageContext = tester.element(find.byType(SuppliersPage));
    final tr = AppLocalizations.of(pageContext);

    Future<String> editSupplier(String oldName, String editedName) async {
      final row = find.ancestor(
        of: find.text(oldName),
        matching: find.byType(ListTile),
      );
      await tester.tap(find.descendant(
        of: row,
        matching: find.byTooltip(tr.text('edit')),
      ));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField).first, editedName);
      await tester.tap(find.text(tr.text('save')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();
      return tester.widget<SelectableText>(find.byType(SelectableText).last).data ?? '';
    }

    final firstTrace = await editSupplier('A02 direct first', 'A02 first edited');
    expect(firstTrace, contains('entityId=$firstId'));
    expect(firstTrace, isNot(contains(secondId)));
    expect(firstTrace, isNot(contains('unrelated-supplier')));

    await tester.tap(find.text(tr.text('close')));
    await tester.pumpAndSettle();
    final secondTrace = await editSupplier('A02 direct second', 'A02 second edited');
    expect(secondTrace, contains('entityId=$secondId'));
    expect(secondTrace, isNot(contains(firstId)));
    expect(secondTrace, isNot(contains('unrelated-supplier')));
  });

  testWidgets('failed Direct supplier save keeps the draft failure visible without a success trace', (tester) async {
    final fixture = (await tester.runAsync<M03Fixture>(
      () => M03Fixture.open(syncMode: SyncMode.directConnected),
    ))!;
    addTearDown(fixture.close);
    m03UseWideView(tester);
    const supplierId = 'A02-T01C-DIRECT-FAILURE';
    await fixture.store.commerce.addOrUpdateSupplier(
      _supplier(supplierId, 'A02 stable supplier'),
    );
    final database = SqliteMigrationManager.database!;
    await database.customStatement('''
      CREATE TRIGGER a02_abort_supplier_edit BEFORE UPDATE ON suppliers
      WHEN NEW.id = '$supplierId'
      BEGIN SELECT RAISE(ABORT, 'injected A02 supplier save failure'); END
    ''');
    addTearDown(() async {
      await database.customStatement(
        'DROP TRIGGER IF EXISTS a02_abort_supplier_edit',
      );
    });

    await tester.pumpWidget(m03App(SuppliersPage(store: fixture.store)));
    await tester.pumpAndSettle();
    final tr = AppLocalizations.of(tester.element(find.byType(SuppliersPage)));
    final row = find.ancestor(
      of: find.text('A02 stable supplier'),
      matching: find.byType(ListTile),
    );
    await tester.tap(find.descendant(
      of: row,
      matching: find.byTooltip(tr.text('edit')),
    ));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, 'A02 failed edit');
    await tester.tap(find.text(tr.text('save')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();

    expect(find.textContaining('Supplier was not saved:'), findsOneWidget);
    expect(find.byType(SelectableText), findsNothing);
    final rowAfter = await database.customSelect(
      'SELECT name FROM suppliers WHERE id = ?',
      variables: <Variable<Object>>[Variable<String>(supplierId)],
    ).getSingle();
    expect(rowAfter.read<String>('name'), 'A02 stable supplier');
    expect(
      fixture.store.commerce.suppliers
          .singleWhere((supplier) => supplier.id == supplierId)
          .name,
      'A02 stable supplier',
    );
  });
}
