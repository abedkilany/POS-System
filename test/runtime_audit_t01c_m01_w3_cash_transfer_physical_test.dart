import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/features/cash/cash_page.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;
import 'support/test_business_session_context.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('cash transfer reconciles durable locations, ledger and journal',
      () async {
    final store = await support.readyPhase5SqliteStore();
    addTearDown(support.shutdownPhase5SqliteStoreForTesting);
    const fromCode = 'M01-W3-CASH-PHYSICAL-FROM';
    const toCode = 'M01-W3-CASH-PHYSICAL-TO';
    const idempotencyKey = 'm01-w3-cash-physical-transfer';
    final db = SqliteMigrationManager.database!;
    await AccountingService.createCashLocation(
      name: 'M01 W3 physical source drawer',
      type: 'cash_drawer',
      code: fromCode,
      isDefault: false,
      storeId: store.runtime.identity.storeId,
      branchId: store.runtime.identity.branchId,
      deviceId: '',
      createdBy: 'M01 W3 audit owner',
    );
    await AccountingService.createCashLocation(
      name: 'M01 W3 physical destination drawer',
      type: 'cash_drawer',
      code: toCode,
      isDefault: false,
      storeId: store.runtime.identity.storeId,
      branchId: store.runtime.identity.branchId,
      deviceId: '',
      createdBy: 'M01 W3 audit owner',
    );
    final locations = await db.customSelect(
      'SELECT id, code, account_id FROM cash_locations '
      'WHERE code IN (?, ?) AND deleted_at = \'\' ORDER BY code',
      variables: const <Variable<Object>>[
        Variable<String>(fromCode),
        Variable<String>(toCode),
      ],
    ).get();
    expect(locations, hasLength(2));
    final from = locations.singleWhere(
      (row) => row.read<String>('code') == fromCode,
    );
    final to = locations.singleWhere(
      (row) => row.read<String>('code') == toCode,
    );
    final fromId = from.read<String>('id');
    final toId = to.read<String>('id');
    await db.customUpdate(
      'UPDATE cash_locations SET current_balance = ? WHERE id = ?',
      variables: <Variable<Object>>[
        const Variable<double>(100),
        Variable<String>(fromId),
      ],
    );
    await db.customUpdate(
      'UPDATE cash_locations SET current_balance = ? WHERE id = ?',
      variables: <Variable<Object>>[
        const Variable<double>(30),
        Variable<String>(toId),
      ],
    );

    final transferId = await AccountingService.createCashTransfer(
      authorization: TestBusinessSessionContext(),
      fromLocationId: fromId,
      toLocationId: toId,
      amount: 20,
      notes: 'M01 W3 physical transfer fixture',
      createdBy: 'M01 W3 audit owner',
      storeId: store.runtime.identity.storeId,
      branchId: store.runtime.identity.branchId,
      idempotencyKey: idempotencyKey,
    );

    // AUD-T01C-M01-W3-CSH005-PHYSICAL-READS-WRITES
    final durableTransfer = await db.customSelect(
      'SELECT from_location_id, to_location_id, amount, status, '
      'journal_entry_id FROM cash_transfers WHERE id = ? AND deleted_at = \'\'',
      variables: <Variable<Object>>[Variable<String>(transferId)],
    ).getSingle();
    final durableLocations = await db.customSelect(
      'SELECT id, current_balance FROM cash_locations '
      'WHERE id IN (?, ?) ORDER BY id',
      variables: <Variable<Object>>[
        Variable<String>(fromId),
        Variable<String>(toId),
      ],
    ).get();
    final durableLedger = await db.customSelect(
      'SELECT cash_location_id, direction, amount FROM cash_ledger_transactions '
      'WHERE reference_type = ? AND reference_id = ? AND deleted_at = \'\' '
      'ORDER BY direction',
      variables: <Variable<Object>>[
        const Variable<String>('cash_transfer'),
        Variable<String>(transferId),
      ],
    ).get();
    final durableJournalLines = await db.customSelect(
      'SELECT line.account_id, line.debit, line.credit '
      'FROM journal_lines line JOIN journal_entries entry '
      'ON entry.id = line.entry_id '
      'WHERE entry.reference_type = ? AND entry.reference_id = ? '
      'AND entry.status = ? AND entry.deleted_at = \'\' ORDER BY line.account_id',
      variables: <Variable<Object>>[
        const Variable<String>('cash_transfer'),
        Variable<String>(transferId),
        const Variable<String>('posted'),
      ],
    ).get();

    expect(durableTransfer.read<String>('from_location_id'), fromId);
    expect(durableTransfer.read<String>('to_location_id'), toId);
    expect(durableTransfer.read<double>('amount'), 20);
    expect(durableTransfer.read<String>('status'), 'posted');
    expect(durableTransfer.read<String>('journal_entry_id'), isNotEmpty);
    expect(durableLocations, hasLength(2));
    final balances = <String, double>{
      for (final row in durableLocations)
        row.read<String>('id'): row.read<double>('current_balance'),
    };
    expect(balances[fromId], 80);
    expect(balances[toId], 50);
    expect(durableLedger, hasLength(2));
    expect(
      durableLedger.map((row) => row.read<String>('cash_location_id')).toSet(),
      <String>{fromId, toId},
    );
    expect(
      durableLedger.fold<double>(0, (sum, row) => sum + row.read<double>('amount')),
      40,
    );
    expect(durableJournalLines, hasLength(2));
    expect(
      durableJournalLines.fold<double>(0, (sum, row) => sum + row.read<double>('debit')),
      20,
    );
    expect(
      durableJournalLines.fold<double>(0, (sum, row) => sum + row.read<double>('credit')),
      20,
    );
  });

  // AUD-T01C-M01-W3-CSH005-CROSS-MODULE
  testWidgets('Cash page transfer reaches both cash locations and accounting',
      (tester) async {
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final store = await support.readyPhase5SqliteStore();
    addTearDown(support.shutdownPhase5SqliteStoreForTesting);
    await store.security.applySessionUser(
      activeUser: store.security.activeUser!,
      currentRole: 'M01 W3 cash transfer manager',
      permissions: <String>{AppPermission.cashBoxManage},
      rememberLogin: false,
    );
    final db = SqliteMigrationManager.database!;
    await AccountingService.createCashLocation(
      name: 'M01 W3 UI transfer drawer',
      type: 'cash_drawer',
      code: 'M01-W3-CASH-UI-DRAWER',
      isDefault: false,
      storeId: store.runtime.identity.storeId,
      branchId: store.runtime.identity.branchId,
      deviceId: store.runtime.identity.deviceId,
      createdBy: 'M01 W3 cash transfer manager',
    );
    await AccountingService.createCashLocation(
      name: 'M01 W3 UI transfer vault',
      type: 'main_vault',
      code: 'M01-W3-CASH-UI-VAULT',
      isDefault: false,
      storeId: store.runtime.identity.storeId,
      branchId: store.runtime.identity.branchId,
      createdBy: 'M01 W3 cash transfer manager',
    );
    final locations = await db.customSelect(
      'SELECT id, code FROM cash_locations '
      'WHERE code IN (?, ?) AND deleted_at = \'\'',
      variables: const <Variable<Object>>[
        Variable<String>('M01-W3-CASH-UI-DRAWER'),
        Variable<String>('M01-W3-CASH-UI-VAULT'),
      ],
    ).get();
    final drawerId = locations
        .singleWhere((row) => row.read<String>('code') == 'M01-W3-CASH-UI-DRAWER')
        .read<String>('id');
    final vaultId = locations
        .singleWhere((row) => row.read<String>('code') == 'M01-W3-CASH-UI-VAULT')
        .read<String>('id');
    await db.customUpdate(
      'UPDATE cash_locations SET current_balance = ? WHERE id = ?',
      variables: <Variable<Object>>[
        const Variable<double>(30),
        Variable<String>(vaultId),
      ],
    );
    await AccountingService.linkCashDrawerToDevice(
      cashLocationId: drawerId,
      deviceId: store.runtime.identity.deviceId,
      branchId: store.runtime.identity.branchId,
    );
    await AccountingService.openCashDrawer(
      authorization: store,
      drawerNo: 'M01 W3 UI transfer drawer',
      openingBalance: 100,
      cashLocationId: drawerId,
      openedBy: 'M01 W3 cash transfer manager',
      openedByUserId: store.security.activeUser!.id,
      storeId: store.runtime.identity.storeId,
      branchId: store.runtime.identity.branchId,
      deviceId: store.runtime.identity.deviceId,
    );

    await tester.pumpWidget(MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
      home: Scaffold(body: CashPage(store: store)),
    ));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final transferButton = find.ancestor(
      of: find.text('Transfer'),
      matching: find.byType(OutlinedButton),
    );
    expect(transferButton, findsOneWidget);
    await tester.tap(transferButton);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final transferAmount = find.byWidgetPredicate(
      (widget) =>
          widget is TextField &&
          widget.decoration?.labelText ==
              AppLocalizations.of(tester.element(find.byType(CashPage)))
                  .text('amount'),
    );
    expect(transferAmount, findsOneWidget);
    await tester.enterText(transferAmount, '20');
    await tester.tap(find.text('Transfer').last);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));

    final transfer = await db.customSelect(
      'SELECT id, amount, from_location_id, to_location_id, status '
      'FROM cash_transfers WHERE from_location_id = ? AND to_location_id = ? '
      'AND deleted_at = \'\'',
      variables: <Variable<Object>>[
        Variable<String>(drawerId),
        Variable<String>(vaultId),
      ],
    ).getSingle();
    final balances = await db.customSelect(
      'SELECT id, current_balance FROM cash_locations WHERE id IN (?, ?)',
      variables: <Variable<Object>>[
        Variable<String>(drawerId),
        Variable<String>(vaultId),
      ],
    ).get();
    final ledger = await db.customSelect(
      'SELECT cash_location_id, direction, amount FROM cash_ledger_transactions '
      'WHERE reference_type = ? AND reference_id = ? AND deleted_at = \'\'',
      variables: <Variable<Object>>[
        const Variable<String>('cash_transfer'),
        Variable<String>(transfer.read<String>('id')),
      ],
    ).get();
    expect(transfer.read<double>('amount'), 20);
    expect(transfer.read<String>('status'), 'posted');
    expect(transfer.read<String>('from_location_id'), drawerId);
    expect(transfer.read<String>('to_location_id'), vaultId);
    final balanceById = <String, double>{
      for (final row in balances)
        row.read<String>('id'): row.read<double>('current_balance'),
    };
    expect(balanceById[drawerId], 80);
    expect(balanceById[vaultId], 50);
    expect(ledger, hasLength(2));
    expect(tester.takeException(), isNull);
  });
}
