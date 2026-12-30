import 'dart:io';

import 'package:drift/drift.dart' show Variable;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/features/accounting/accounting_page.dart';

import 'runtime_audit_r17_a01_w3_acc008_retry_test.dart' as acc008;
import 'runtime_audit_r17_a01_w3_acc010_retry_test.dart' as acc010;
import 'runtime_audit_t01c_m03_fixture.dart';

Future<AppLocalizations> _mountAccounting(
  WidgetTester tester,
  LostCommitResponseDatabase database,
) async {
  m03UseWideView(tester);
  final fixture = (await tester.runAsync(
    () => M03Fixture.open(databaseOverride: database),
  ))!;
  await tester.pumpWidget(m03App(Scaffold(
    body: AccountingPage(store: fixture.store),
  )));
  await tester.pumpAndSettle(const Duration(milliseconds: 100));
  final administration = find.widgetWithText(Tab, 'Administration');
  await tester.ensureVisible(administration);
  await tester.tap(administration);
  await tester.pumpAndSettle(const Duration(milliseconds: 100));
  return AppLocalizations.of(tester.element(find.byType(AccountingPage)));
}

Future<void> _openEditor(WidgetTester tester, String button) async {
  final launcher = find.widgetWithText(FilledButton, button);
  await tester.ensureVisible(launcher);
  await tester.tap(launcher);
  await tester.pumpAndSettle(const Duration(milliseconds: 100));
}

Finder _editorControl(Type type, {String? caption}) {
  final child = caption == null
      ? find.byType(type)
      : find.widgetWithText(type, caption);
  return find.descendant(of: find.byType(AlertDialog), matching: child);
}

String _source(String path) => File(path).readAsStringSync();

void main() {
  acc008.main();
  acc010.main();

  testWidgets(
    'ACC-017 and ACC-018 mounted asset reversals preserve selected and unrelated journal history',
    (tester) async {
      m03UseWideView(tester);
      final fixture = (await tester.runAsync(M03Fixture.open))!;
      final db = fixture.database;
      final branch = fixture.store.runtime.identity.branchId;
      final store = fixture.store.runtime.identity.storeId;
      final device = fixture.store.sync.deviceId;
      final assets = (await tester.runAsync(() async {
        final account = await AccountingService.createAccount(
          code: 'R18-ASSET-REV', name: 'Asset reversal account',
          type: 'asset', normalBalance: 'debit', subtype: 'fixed_equipment',
        );
        final ids = <String, String>{};
        for (final (name, life) in [
          ('Audit returned asset', 0),
          ('Audit selected installments', 12),
          ('Audit retained installments', 12),
        ]) {
          await AccountingService.createFixedAsset(
            code: 'R18-REV-${ids.length}', name: name, category: 'equipment',
            acquisitionDate: DateTime.utc(2026, 1, 1), purchaseValue: 240,
            usefulLifeMonths: life, assetAccountId: account.id,
            paymentAccountId: 'acc_cash', storeId: store, branchId: branch,
            deviceId: device,
          );
          final row = await db.customSelect(
            'SELECT id FROM fixed_assets WHERE name = ?',
            variables: [Variable(name)],
          ).getSingle();
          final id = row.read<String>('id');
          ids[name] = id;
          if (life > 0) {
            expect(await AccountingService.runDepreciationForAsset(
              assetId: id, throughDate: DateTime.utc(2026, 2, 28),
            ), 2);
          }
        }
        return ids;
      }))!;
      final returnedId = assets['Audit returned asset']!;
      final selectedId = assets['Audit selected installments']!;
      final retainedId = assets['Audit retained installments']!;
      Future<List<Map<String, Object?>>> schedule(String id) async =>
        (await db.customSelect(
          'SELECT id, journal_entry_id, period_key, amount, deleted_at '
          'FROM fixed_asset_depreciation WHERE asset_id = ? ORDER BY period_key',
          variables: [Variable(id)],
        ).get()).map((row) => row.data).toList();
      Future<String> acquisition(String id) async => (await db.customSelect(
        "SELECT id FROM journal_entries WHERE reference_type = 'fixed_asset' AND reference_id = ?",
        variables: [Variable(id)],
      ).getSingle()).read<String>('id');
      final original = (await tester.runAsync(() => acquisition(returnedId)))!;
      final selected = (await tester.runAsync(() => schedule(selectedId)))!;
      final retained = (await tester.runAsync(() => schedule(retainedId)))!;
      expect(selected, hasLength(2));
      expect(retained, hasLength(2));

      await tester.pumpWidget(m03App(Scaffold(
        body: AccountingPage(store: fixture.store),
      )));
      await tester.pumpAndSettle();
      final administration = find.widgetWithText(Tab, 'Administration');
      await tester.ensureVisible(administration);
      await tester.tap(administration);
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(tester.element(find.byType(AccountingPage)));
      final fixedAssets = find.widgetWithText(ExpansionTile, tr.text('fixed_assets'));
      if (fixedAssets.evaluate().isEmpty) {
        await tester.scrollUntilVisible(fixedAssets, 350,
          scrollable: find.byType(Scrollable).last);
      }
      await tester.ensureVisible(fixedAssets);
      await tester.tap(fixedAssets);
      await tester.pumpAndSettle();

      Future<void> reverse(String asset, String action) async {
        final tile = find.ancestor(of: find.text(asset), matching: find.byType(ListTile)).first;
        final button = find.descendant(of: tile, matching: find.text(action));
        await tester.ensureVisible(button);
        await tester.tap(button);
        await tester.pumpAndSettle();
        await tester.enterText(_editorControl(TextField), 'Verified correction');
        await tester.tap(_editorControl(FilledButton, caption: action));
        await tester.pumpAndSettle();
      }

      await reverse('Audit returned asset', 'Reverse acquisition');
      expect(find.text('Asset acquisition reversed with history preserved.'), findsOneWidget);
      await reverse('Audit selected installments', 'Reverse depreciation');
      expect(find.text('2 depreciation installment(s) reversed with history preserved.'), findsOneWidget);

      await tester.runAsync(() async {
        final returned = await db.customSelect(
          'SELECT status, deleted_at FROM fixed_assets WHERE id = ?',
          variables: [Variable(returnedId)],
        ).getSingle();
        expect(returned.read<String>('status'), 'inactive');
        expect(returned.read<String>('deleted_at'), isEmpty);
        final updated = await schedule(selectedId);
        expect(updated.map((row) => row['id']), selected.map((row) => row['id']));
        expect(updated.map((row) => row['amount']), [20.0, 20.0]);
        expect(updated.every((row) => (row['deleted_at'] as String).isNotEmpty), isTrue);
        expect(await schedule(retainedId), retained);
        for (final id in [original, ...selected.map((row) => row['journal_entry_id'] as String)]) {
          final rows = await db.customSelect(
            'SELECT id, status FROM journal_entries WHERE id = ? OR reversed_entry_id = ?',
            variables: [Variable(id), Variable(id)],
          ).get();
          expect(rows, hasLength(2));
          expect(rows.singleWhere((row) => row.data['id'] == id).data['status'], 'reversed');
          final inverse = rows.singleWhere((row) => row.data['id'] != id);
          expect(inverse.data['status'], 'posted');
          final lines = await db.customSelect(
            'SELECT entry_id, SUM(debit) AS debit, SUM(credit) AS credit '
            'FROM journal_lines WHERE entry_id IN (?, ?) GROUP BY entry_id',
            variables: [Variable(id), Variable(inverse.read<String>('id'))],
          ).get();
          final before = lines.singleWhere((row) => row.data['entry_id'] == id);
          final offset = lines.singleWhere((row) => row.data['entry_id'] != id);
          expect(offset.data['debit'], before.data['credit']);
          expect(offset.data['credit'], before.data['debit']);
        }
      });
    },
  );

  testWidgets(
    'ACC-008 mounted drawer retry after lost commit result retains one location, account and audit',
    (tester) async {
      final database = LostCommitResponseDatabase();
      final tr = await _mountAccounting(tester, database);
      await _openEditor(tester, tr.text('create_cash_drawer'));
      final fields = _editorControl(TextField);
      final originalCode = tester.widget<TextField>(fields.at(0)).controller!.text;
      await tester.enterText(fields.at(1), 'Audit replay drawer');
      await tester.enterText(fields.at(2), 'Intent preimage');
      database.dropNextResult = true;
      await tester.tap(_editorControl(FilledButton, caption: tr.text('create')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.textContaining('Fixture discarded committed result'), findsOneWidget);

      final first = await database.customSelect(
        "SELECT id, code, account_id, notes FROM cash_locations WHERE name = 'Audit replay drawer'",
      ).getSingle();
      expect(first.read<String>('code'), originalCode);
      expect(first.read<String>('notes'), 'Intent preimage');
      await tester.tap(find.widgetWithText(SnackBarAction, tr.text('retry')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(tester.widget<TextField>(fields.at(0)).controller!.text, originalCode);
      expect(tester.widget<TextField>(fields.at(1)).controller!.text, 'Audit replay drawer');
      await tester.tap(_editorControl(FilledButton, caption: tr.text('create')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      final locations = await database.customSelect(
        "SELECT id, code, account_id, notes FROM cash_locations WHERE name = 'Audit replay drawer'",
      ).get();
      expect(locations.map((row) => row.data), [first.data]);
      final linked = await database.customSelect(
        'SELECT id FROM accounts WHERE id = ?',
        variables: [Variable<String>(first.read<String>('account_id'))],
      ).get();
      expect(linked, hasLength(1));
      final audit = await database.customSelect(
        "SELECT id FROM accounting_audit_log WHERE action = 'create_cash_location' AND entity_id = ?",
        variables: [Variable<String>(first.read<String>('id'))],
      ).get();
      expect(audit, hasLength(1));
    },
  );

  testWidgets(
    'ACC-010 mounted payment retry keeps one account and rejects changed payload under its original intent',
    (tester) async {
      final database = LostCommitResponseDatabase();
      final tr = await _mountAccounting(tester, database);
      await _openEditor(tester, tr.text('payment_account'));
      final name = _editorControl(TextField);
      await tester.enterText(name, 'Audit replay bank');
      database.dropNextResult = true;
      await tester.tap(_editorControl(FilledButton, caption: tr.text('create')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.textContaining('Fixture discarded committed result'), findsOneWidget);
      final original = await database.customSelect(
        "SELECT id, name, account_id FROM payment_accounts WHERE name = 'Audit replay bank'",
      ).getSingle();
      expect(original.read<String>('id'), startsWith('payacc_account-'));
      final retry = find.widgetWithText(SnackBarAction, tr.text('retry'));

      await tester.tap(retry);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(tester.widget<TextField>(name).controller!.text, 'Audit replay bank');
      await tester.enterText(name, 'Conflicting bank account');
      await tester.tap(_editorControl(FilledButton, caption: tr.text('create')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.textContaining('Payment account request identity is already in use'), findsOneWidget);
      await tester.tap(retry);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.enterText(name, 'Audit replay bank');
      await tester.tap(_editorControl(FilledButton, caption: tr.text('create')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      final accounts = await database.customSelect(
        "SELECT id, name, account_id FROM payment_accounts "
        "WHERE name IN ('Audit replay bank', 'Conflicting bank account')",
      ).get();
      expect(accounts.map((row) => row.data), [original.data]);
      final audit = await database.customSelect(
        "SELECT id FROM accounting_audit_log WHERE action = 'create_payment_account' AND entity_id = ?",
        variables: [Variable<String>(original.read<String>('id'))],
      ).get();
      expect(audit, hasLength(1));
    },
  );

  test('cash and payment dialog callers retain their retry identities', () {
    final cash = _source('lib/features/accounting/accounting_page_advanced_cash.dart');
    expect(cash, contains('final pending = _pendingCashLocationRequest;'));
    expect(cash, contains('pending?.code ??'));
    expect(cash, contains('code: request.code,'));
    expect(cash, contains('await AccountingService.createCashLocation('));

    final payment = _source('lib/features/accounting/accounting_page_advanced_operations.dart');
    expect(payment, contains('final pending = _pendingPaymentAccountRequest;'));
    expect(payment, contains('pending?.requestId ??'));
    expect(payment, contains('requestId: request.requestId,'));
    expect(payment, contains('await AccountingService.createPaymentAccount('));
  });
}
