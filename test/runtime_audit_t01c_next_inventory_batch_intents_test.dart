import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show QueryRow, Variable;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/features/inventory/inventory_page.dart';
import 'package:ventio/models/app_identity.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;
import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  testWidgets(
    'INV-008 mounted status retry and cold replay commit one transition per actual change',
    (tester) async {
      m03UseWideView(tester);
      final root = await Directory.systemTemp.createTemp('r18-batch-status');
      addTearDown(() => root.delete(recursive: true));
      final file = File('${root.path}/batch.sqlite');
      final protected = <String, String>{};
      final database = LostCommitResponseDatabase(file: file);
      var fixture = (await tester.runAsync(
        () => M03Fixture.open(
          databaseOverride: database,
          secureStorageValues: protected,
          syncMode: SyncMode.directConnected,
        ),
      ))!;
      final batch = (await tester.runAsync(() async {
        await fixture.store.catalog.addOrUpdateProduct(
          support.phase5Product(
            id: 'r18-batch-status-product',
            code: 'R18-BATCH-STATUS',
            stock: 0,
          ),
        );
        final warehouse = await fixture.store.inventory.createWarehouse(
          name: 'R18 batch status warehouse',
          code: 'R18-BS',
        );
        await fixture.store.inventory.adjustStock(
          productId: 'r18-batch-status-product',
          warehouseId: warehouse.id,
          quantityDelta: 5,
          reason: 'Initial stock',
          operationReferenceId: 'r18-status-opening',
        );
        return fixture.database
            .customSelect(
              "SELECT id, version FROM inventory_batches WHERE source_id = 'r18-status-opening'",
            )
            .getSingle();
      }))!;
      final batchId = batch.read<String>('id');
      final originalVersion = batch.read<int>('version');
      Future<List<QueryRow>> events() => fixture.database
          .customSelect(
            "SELECT id, payload_json FROM sync_events WHERE entity_type = 'inventory_batch' "
            "AND entity_id = ? AND operation = 'status' ORDER BY sequence",
            variables: [Variable(batchId)],
          )
          .get();
      Future<Map<String, Object?>> readBatch() async =>
          (await fixture.database
                  .customSelect(
                    'SELECT status, version FROM inventory_batches WHERE id = ?',
                    variables: [Variable(batchId)],
                  )
                  .getSingle())
              .data;

      await tester.pumpWidget(
        m03App(Scaffold(body: InventoryPage(store: fixture.store))),
      );
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(
        tester.element(find.byType(InventoryPage)),
      );
      final batches = find.widgetWithText(Tab, tr.text('unified_batch'));
      await tester.ensureVisible(batches);
      await tester.tap(batches);
      await tester.pumpAndSettle();

      final menu = find.byType(PopupMenuButton<String>);
      expect(menu, findsOneWidget);
      await tester.tap(menu);
      await tester.pumpAndSettle();
      database.dropNextResult = true;
      await tester.tap(find.text(tr.text('block_batch')));
      await tester.pumpAndSettle();
      expect(find.text(tr.text('save_failed')), findsOneWidget);
      expect(await readBatch(), {
        'status': 'blocked',
        'version': originalVersion + 1,
      });
      final first = (await events()).single;
      final payload = jsonDecode(first.read<String>('payload_json')) as Map;
      final requestId = payload['requestId'] as String;
      expect(requestId, isNotEmpty);

      await tester.tap(find.widgetWithText(SnackBarAction, tr.text('retry')));
      await tester.pumpAndSettle();
      expect((await events()).single.data, first.data);
      expect(
        fixture.store.sync.changes.where((row) => row.id == first.data['id']),
        hasLength(1),
      );

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(fixture.close);
      fixture = (await tester.runAsync(
        () => M03Fixture.open(
          file: file,
          secureStorageValues: protected,
          preserveExistingIdentity: true,
        ),
      ))!;
      await fixture.store.inventory.setExpiryBatchStatus(
        batchId,
        'blocked',
        requestId: requestId,
      );
      expect((await events()).single.data, first.data);
      await expectLater(
        fixture.store.inventory.setExpiryBatchStatus(
          batchId,
          'active',
          requestId: requestId,
        ),
        throwsStateError,
      );
      final next = 'r18-independent-activation';
      await fixture.store.inventory.setExpiryBatchStatus(
        batchId,
        'active',
        requestId: next,
      );
      await fixture.store.inventory.setExpiryBatchStatus(
        batchId,
        'blocked',
        requestId: requestId,
      );
      await fixture.store.inventory.setExpiryBatchStatus(
        batchId,
        'active',
        requestId: 'r18-no-change-active',
      );
      expect(await readBatch(), {
        'status': 'active',
        'version': originalVersion + 2,
      });
      final after = await events();
      expect(after, hasLength(2));
      expect(after.first.data, first.data);
      expect(
        (jsonDecode(after.last.read<String>('payload_json'))
            as Map)['requestId'],
        next,
      );
    },
  );
}
