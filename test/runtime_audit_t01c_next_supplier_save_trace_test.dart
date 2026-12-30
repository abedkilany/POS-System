import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/app_logging_service.dart';
import 'package:ventio/core/services/sync_diagnostics_log.dart';
import 'package:ventio/core/services/direct_control_plane_service.dart';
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
  final queue = await database.customSelect(
    "SELECT q.change_id FROM sync_queue q JOIN sync_events e ON e.id = q.change_id "
    "WHERE e.entity_type = 'supplier' AND e.entity_id = ? ORDER BY q.change_id",
    variables: [Variable<String>(supplierId)],
  ).get();
  return <String, Object?>{
    'supplier': supplier.data,
    'queue': queue.map((row) => row.read<String>('change_id')).toList(),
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

    final secureValues = <String, String>{};
    final first = await M03Fixture.open(file: file, secureStorageValues: secureValues);
    const supplierId = 'A02-T01C-SUP-002';
    await first.store.commerce.addOrUpdateSupplier(
      _supplier(supplierId, 'A02 first name', notes: 'before'),
    );
    await first.store.commerce.addOrUpdateSupplier(
      _supplier(supplierId, 'A02 committed name', notes: 'same accepted edit'),
      requestId: 'supplier-first-edit',
    );
    await AuditLogger.flushPending();
    final committed = await _snapshot(supplierId);
    await first.close();

    final reopened = await M03Fixture.open(
      file: file, secureStorageValues: secureValues, preserveExistingIdentity: true,
    );
    addTearDown(reopened.close);
    final persisted = reopened.store.commerce.suppliers
        .singleWhere((supplier) => supplier.id == supplierId);
    await Future.wait<void>(<Future<void>>[
      reopened.store.commerce.addOrUpdateSupplier(persisted, requestId: 'supplier-first-edit'),
      reopened.store.commerce.addOrUpdateSupplier(persisted, requestId: 'supplier-first-edit'),
    ]);
    await AuditLogger.flushPending();
    expect(await _snapshot(supplierId), committed,
        reason: 'same business fields after a fresh store open must not update version, sync, or audit');

    await expectLater(
      reopened.store.commerce.addOrUpdateSupplier(
        persisted.copyWith(notes: 'mismatched intent'),
        requestId: 'supplier-first-edit',
      ),
      throwsStateError,
    );
    expect(await _snapshot(supplierId), committed);
    await reopened.store.commerce.addOrUpdateSupplier(
      persisted.copyWith(notes: 'deliberate later edit'),
      requestId: 'supplier-second-edit',
    );
    await AuditLogger.flushPending();
    final later = await _snapshot(supplierId);
    final row = later['supplier']! as Map<String, Object?>;
    expect(row['notes'], 'deliberate later edit');
    expect(later['syncCount'], (committed['syncCount'] as int) + 1);
    expect(later['auditCount'], (committed['auditCount'] as int) + 1);
  });

  testWidgets(
    'AUX-030 overlapping mounted Direct supplier edits show and copy only their own committed trace',
    (tester) async {
      tester.view.physicalSize = const Size(2200, 1280);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final fixture = (await tester.runAsync(
        () => M03Fixture.open(syncMode: SyncMode.directConnected),
      ))!;
      const firstId = 'A02-T01C-DIRECT-FIRST';
      const secondId = 'A02-T01C-DIRECT-SECOND';
      await tester.runAsync(() async {
        await fixture.store.commerce.addOrUpdateSupplier(_supplier(firstId, 'A02 direct first'));
        await fixture.store.commerce.addOrUpdateSupplier(_supplier(secondId, 'A02 direct second'));
      });
      SyncDiagnosticsLog.clear();
      final captured = <String>[];
      final clipboard = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      clipboard.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          captured.add((call.arguments as Map)['text'] as String);
        }
        return null;
      });
      addTearDown(() => clipboard.setMockMethodCallHandler(SystemChannels.platform, null));
      await tester.pumpWidget(Directionality(
        textDirection: TextDirection.ltr,
        child: Row(children: [
          for (final id in [firstId, secondId])
            Expanded(child: KeyedSubtree(key: ValueKey(id), child: m03App(
              Scaffold(body: SuppliersPage(store: fixture.store)),
            ))),
        ]),
      ));
      await tester.pumpAndSettle();
      final first = find.byKey(const ValueKey(firstId));
      final second = find.byKey(const ValueKey(secondId));
      final tr = AppLocalizations.of(tester.element(_inside(first, find.byType(SuppliersPage))));
      await _openSupplierEdit(tester, first, tr, 'A02 direct first', 'A02 first edited');
      await _openSupplierEdit(tester, second, tr, 'A02 direct second', 'A02 second edited');

      final started = Completer<void>();
      final release = Completer<void>();
      late Future<void> blocked;
      addTearDown(() { if (!release.isCompleted) release.complete(); });
      await tester.runAsync(() async {
        blocked = fixture.database.transaction(() async {
          started.complete();
          await release.future;
        });
        await started.future;
      });
      for (final scope in [first, second]) {
        await tester.tap(_inside(scope, find.widgetWithText(FilledButton, tr.text('save'))));
        await tester.pump(const Duration(milliseconds: 200));
      }
      expect(find.byType(SelectableText), findsNothing);
      release.complete();
      await tester.runAsync(() => blocked);
      await tester.pumpAndSettle();

      final firstTrace = tester.widget<SelectableText>(_inside(first, find.byType(SelectableText))).data!;
      final secondTrace = tester.widget<SelectableText>(_inside(second, find.byType(SelectableText))).data!;
      expect(firstTrace, contains('entityId=$firstId'));
      expect(firstTrace, isNot(contains(secondId)));
      expect(secondTrace, contains('entityId=$secondId'));
      expect(secondTrace, isNot(contains(firstId)));
      final events = fixture.store.sync.changes.where((event) =>
        event.entityType == 'supplier' && event.operation == 'update').toList();
      expect(events, hasLength(2));
      final firstEvent = events.singleWhere((event) => event.entityId == firstId);
      final secondEvent = events.singleWhere((event) => event.entityId == secondId);
      expect(firstTrace, contains('id=${firstEvent.id}'));
      expect(secondTrace, contains('id=${secondEvent.id}'));
      expect(firstEvent.payload['supplierSaveRequestId'],
          isNot(secondEvent.payload['supplierSaveRequestId']));
      await tester.tap(_inside(first, find.widgetWithText(TextButton, tr.text('copy_trace'))));
      await tester.tap(_inside(second, find.widgetWithText(TextButton, tr.text('copy_trace'))));
      expect(captured, [firstTrace, secondTrace]);
    },
  );

  testWidgets(
    'AUX-030 late supplier audit fault retains durable preimages and retries the original draft',
    (tester) async {
      m03UseWideView(tester);
      final fixture = (await tester.runAsync(
        () => M03Fixture.open(syncMode: SyncMode.directConnected),
      ))!;
      const supplierId = 'A02-T01C-DIRECT-FAILURE';
      await tester.runAsync(() async {
        await const VpsControlPlaneSettings(
          enabled: true, apiBaseUrl: 'https://audit-suppliers.invalid',
        ).save();
        await fixture.store.commerce.addOrUpdateSupplier(_supplier(supplierId, 'A02 stable supplier'));
      });
      final preimage = await _snapshot(supplierId);
      SyncDiagnosticsLog.clear();
      final db = fixture.database;
      await db.customStatement('''
        CREATE TEMP TRIGGER a02_abort_supplier_audit BEFORE INSERT ON main.audit_logs
        WHEN NEW.entity_id = '$supplierId' AND NEW.action = 'update'
        BEGIN SELECT RAISE(ABORT, 'injected A02 late supplier audit failure'); END
      ''');
      const host = ValueKey('supplier-failure-host');
      await tester.pumpWidget(KeyedSubtree(key: host, child: m03App(
        Scaffold(body: SuppliersPage(store: fixture.store)),
      )));
      await tester.pumpAndSettle();
      final scope = find.byKey(host);
      final tr = AppLocalizations.of(tester.element(find.byType(SuppliersPage)));
      await _openSupplierEdit(tester, scope, tr, 'A02 stable supplier', 'A02 retryable draft');
      await tester.tap(find.widgetWithText(FilledButton, tr.text('save')));
      await tester.pumpAndSettle();
      expect(find.textContaining('injected A02 late supplier audit failure'), findsOneWidget);
      expect(find.byType(SelectableText), findsNothing);
      expect(await _snapshot(supplierId), preimage);
      expect(fixture.store.commerce.suppliers.singleWhere((item) => item.id == supplierId).name, 'A02 stable supplier');
      expect(SyncDiagnosticsLog.lines.value.where((line) => line.startsWith('[SUPPLIER_SAVE]')), isEmpty);

      await db.customStatement('DROP TRIGGER a02_abort_supplier_audit');
      await tester.tap(find.widgetWithText(SnackBarAction, tr.text('retry')));
      await tester.pumpAndSettle();
      final after = await _snapshot(supplierId);
      expect((after['supplier'] as Map)['name'], 'A02 retryable draft');
      expect(after['syncCount'], (preimage['syncCount'] as int) + 1);
      expect(after['auditCount'], (preimage['auditCount'] as int) + 1);
      final trace = tester.widget<SelectableText>(find.byType(SelectableText)).data!;
      expect(trace, contains('entityId=$supplierId'));
      expect(trace, contains('name=A02 retryable draft'));
    },
  );

  testWidgets(
    'AUX-030 mounted retry after lost response and SQLite reopen reads only the matching supplier trace',
    (tester) async {
      m03UseWideView(tester);
      final directory = (await tester.runAsync(
        () => Directory.systemTemp.createTemp('a02-supplier-widget-reopen-'),
      ))!;
      final file = File('${directory.path}/supplier.sqlite');
      final secureValues = <String, String>{};
      final database = LostCommitResponseDatabase(file: file);
      var fixture = (await tester.runAsync(() => M03Fixture.open(
        databaseOverride: database,
        syncMode: SyncMode.directConnected,
        secureStorageValues: secureValues,
      )))!;
      addTearDown(() async {
        await fixture.close();
        if (await directory.exists()) await directory.delete(recursive: true);
      });
      const supplierId = 'A02-REOPEN-SUPPLIER';
      final store = fixture.store;
      await tester.runAsync(() => store.commerce.addOrUpdateSupplier(
        _supplier(supplierId, 'Supplier before response loss'),
      ));
      const host = ValueKey('supplier-reopen-host');
      Future<void> mount() async {
        await tester.pumpWidget(KeyedSubtree(key: host, child: m03App(
          Scaffold(body: SuppliersPage(store: fixture.store)),
        )));
        await tester.pumpAndSettle();
      }

      await mount();
      final scope = find.byKey(host);
      final tr = AppLocalizations.of(tester.element(find.byType(SuppliersPage)));
      await _openSupplierEdit(tester, scope, tr, 'Supplier before response loss', 'Supplier committed once');
      database.dropNextResult = true;
      await tester.tap(find.widgetWithText(FilledButton, tr.text('save')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Fixture discarded committed result'), findsOneWidget);
      expect(find.byType(SelectableText), findsNothing);
      final committed = await _snapshot(supplierId);
      await tester.tap(find.widgetWithText(SnackBarAction, tr.text('retry')));
      await tester.pumpAndSettle();
      expect(await _snapshot(supplierId), committed);
      final update = fixture.store.sync.changes.singleWhere((event) =>
        event.entityId == supplierId && event.operation == 'update');
      final shown = tester.widget<SelectableText>(find.byType(SelectableText)).data!;
      expect(shown, contains('id=${update.id}'));
      expect(update.payload['supplierSaveRequestId'], isNotEmpty);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(fixture.close);
      fixture = (await tester.runAsync(() => M03Fixture.open(
        file: file,
        secureStorageValues: secureValues,
        preserveExistingIdentity: true,
      )))!;
      expect(await _snapshot(supplierId), committed);
      await mount();
      expect(find.text('Supplier committed once'), findsOneWidget);
      expect(find.byType(SelectableText), findsNothing);
      await _openSupplierEdit(tester, scope, tr, 'Supplier committed once', 'Supplier later edit');
      await tester.tap(find.widgetWithText(FilledButton, tr.text('save')));
      await tester.pumpAndSettle();
      final later = tester.widget<SelectableText>(find.byType(SelectableText)).data!;
      expect(later, isNot(contains('id=${update.id} ')));
      expect(later, contains('name=Supplier later edit'));
    },
  );
}

Finder _inside(Finder root, Finder child) =>
    find.descendant(of: root, matching: child);

Future<void> _openSupplierEdit(
  WidgetTester tester, Finder scope, AppLocalizations tr,
  String previousName, String newName,
) async {
  final row = find.ancestor(
    of: _inside(scope, find.text(previousName)),
    matching: find.byType(ListTile),
  );
  await tester.tap(_inside(row, find.byTooltip(tr.text('edit'))));
  await tester.pumpAndSettle();
  final firstName = _inside(
    _inside(scope, find.byType(AlertDialog)), find.byType(TextFormField),
  ).first;
  await tester.enterText(firstName, newName);
}
