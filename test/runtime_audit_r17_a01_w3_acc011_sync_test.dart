import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:drift/drift.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/features/accounting/accounting_page.dart';
import 'package:ventio/models/app_identity.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  testWidgets('ACC-011 mounted cheque creation reaches a fresh same-company receiver',
      (tester) async {
    m03UseWideView(tester);
    final source = await m03OpenWidgetFixture(tester);
    final host = source.store;
    final identity = host.runtime.identity;
    await tester.pumpWidget(m03App(AccountingPage(store: host)));
    await tester.pumpAndSettle();
    final administration = find.text('Administration').first;
    await tester.ensureVisible(administration);
    await tester.tap(administration);
    await tester.pumpAndSettle();
    final tr = AppLocalizations.of(tester.element(find.byType(AccountingPage)));

    Future<void> createCheque(String number) async {
      final action = find.widgetWithText(FilledButton, tr.text('cheque'));
      await tester.ensureVisible(action);
      await tester.tap(action);
      await tester.pumpAndSettle();
      final dialog = find.byType(AlertDialog).last;
      final fields = find.descendant(of: dialog, matching: find.byType(TextField));
      await tester.enterText(fields.at(0), number);
      await tester.enterText(fields.at(1), 'Audit supplier');
      await tester.enterText(fields.at(2), 'Audit bank');
      await tester.enterText(fields.at(3), '125.50');
      await tester.tap(find.descendant(
        of: dialog,
        matching: find.widgetWithText(FilledButton, tr.text('create')),
      ));
      await tester.pumpAndSettle();
    }

    await createCheque('R17-ACC011-SNAPSHOT');
    await tester.runAsync(host.sync.recordPhase8AccountingMutationForSync);
    final chunks = (await tester.runAsync(
      () => host.sync.exportSnapshotChunks(kind: 'full_store'),
    ))!;
    final snapshot = jsonEncode(<String, Object?>{'snapshotChunks': chunks});
    final snapshotPayload = host.sync.snapshotPayloadFromChunks(chunks);
    final snapshotCheques = snapshotPayload['cheques'] as List;
    expect(
      snapshotCheques.where((row) =>
          (row as Map)['cheque_no'] == 'R17-ACC011-SNAPSHOT'),
      hasLength(1),
    );
    final snapshotAudit = snapshotPayload['accountingAuditLog'] as List;
    expect(
      snapshotAudit.where((row) =>
          (row as Map)['action'] == 'create_cheque' &&
          (row as Map)['details'] == 'R17-ACC011-SNAPSHOT'),
      hasLength(1),
    );

    await createCheque('R17-ACC011-DELTA');
    await tester.runAsync(host.sync.recordPhase8AccountingMutationForSync);
    final delta = host.sync.changes.lastWhere((event) {
      if (event.entityType != 'cash_accounting_delta') return false;
      final collections = event.payload['collections'] as Map;
      return (collections['cheques'] as List? ?? []).any(
        (row) => (row as Map)['cheque_no'] == 'R17-ACC011-DELTA',
      );
    });
    final deltaCollections = delta.payload['collections'] as Map;
    expect(
      (deltaCollections['accountingAuditLog'] as List? ?? []).where(
        (row) => (row as Map)['action'] == 'create_cheque' &&
            (row as Map)['details'] == 'R17-ACC011-DELTA',
      ),
      hasLength(1),
    );
    expect(delta.storeId, identity.storeId);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(source.close);
    await tester.runAsync(() async {
      final receiver = await M03Fixture.open(
        role: DeviceRole.client,
        pairedHostDeviceId: identity.deviceId,
      );
      final client = receiver.store;
      expect(identical(receiver.database, source.database), isFalse);
      final db = receiver.database;
      await client.sync.importSnapshotJson(snapshot);
      Future<int> chequeCount(String number) async =>
          (await db.customSelect(
            'SELECT COUNT(*) AS n FROM cheques WHERE cheque_no = ?',
            variables: <Variable<Object>>[Variable<String>(number)],
          ).getSingle()).read<int>('n');
      expect(await chequeCount('R17-ACC011-SNAPSHOT'), 1);
      expect(await chequeCount('R17-ACC011-DELTA'), 0);
      final snapshotAuditRows = await db.customSelect(
        "SELECT COUNT(*) AS n FROM accounting_audit_log WHERE action = 'create_cheque' AND details = 'R17-ACC011-SNAPSHOT'",
      ).getSingle();
      expect(snapshotAuditRows.read<int>('n'), 1);

      await expectLater(
        client.sync.applyRemoteChanges(
          [delta.copyWith(storeId: 'ST-R17-FOREIGN')],
          markAppliedAsSynced: true,
        ),
        throwsStateError,
      );
      expect(await chequeCount('R17-ACC011-DELTA'), 0);
      await client.sync.applyRemoteChanges([delta], markAppliedAsSynced: true);
      await client.sync.applyRemoteChanges([delta], markAppliedAsSynced: true);
      expect(await chequeCount('R17-ACC011-DELTA'), 1);
      final received = await db.customSelect(
        'SELECT id, party_name, bank_name, amount, store_id, branch_id FROM cheques '
        "WHERE cheque_no = 'R17-ACC011-DELTA'",
      ).getSingle();
      expect(received.read<String>('party_name'), 'Audit supplier');
      expect(received.read<String>('bank_name'), 'Audit bank');
      expect(received.read<double>('amount'), 125.50);
      expect(received.read<String>('store_id'), identity.storeId);
      expect(received.read<String>('branch_id'), identity.branchId);
      final deltaAuditRows = await db.customSelect(
        "SELECT COUNT(*) AS n FROM accounting_audit_log WHERE action = 'create_cheque' "
        "AND details = 'R17-ACC011-DELTA' AND entity_id = ?",
        variables: <Variable<Object>>[Variable<String>(received.read<String>('id'))],
      ).getSingle();
      expect(deltaAuditRows.read<int>('n'), 1);
      await receiver.close();
    });
  }, timeout: const Timeout(Duration(minutes: 3)));

}
