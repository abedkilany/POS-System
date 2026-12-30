import 'dart:io';

import 'package:drift/drift.dart' show Variable;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';
import 'package:ventio/features/accounting/accounting_page.dart';

import 'runtime_audit_r17_a01_w3_acc008_retry_test.dart' as acc008;
import 'runtime_audit_r17_a01_w3_acc010_retry_test.dart' as acc010;
import 'runtime_audit_t01c_m03_fixture.dart';

class _LostCommitResponseDatabase extends VentioDriftDatabase {
  _LostCommitResponseDatabase() : super(NativeDatabase.memory());

  bool dropNextResult = false;

  @override
  Future<T> transaction<T>(
    Future<T> Function() action, {
    bool requireNew = false,
  }) async {
    final dropResult = dropNextResult;
    if (dropResult) dropNextResult = false;
    final result = await super.transaction(action, requireNew: requireNew);
    if (dropResult) throw StateError('Fixture discarded committed result');
    return result;
  }
}

Future<AppLocalizations> _mountAccounting(
  WidgetTester tester,
  _LostCommitResponseDatabase database,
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
    'ACC-008 mounted drawer retry after lost commit result retains one location, account and audit',
    (tester) async {
      final database = _LostCommitResponseDatabase();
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
      final database = _LostCommitResponseDatabase();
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
