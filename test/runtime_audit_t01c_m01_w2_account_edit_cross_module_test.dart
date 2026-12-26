import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/features/accounting/accounting_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'AUD-T01C-M01-W2-ACC002-CROSS account edit reaches voucher posting on the same account ID',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      final account = await AccountingService.createAccount(
        code: 'M01-W2-ACC002-OLD',
        name: 'M01 W2 account before edit',
        type: 'asset',
        normalBalance: 'debit',
      );
      await AccountingService.createPaymentAccount(
        name: 'M01 W2 account edit payment route',
        type: 'other',
        accountId: account.id,
        isDefault: true,
      );

      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm01-w2-acc002-account-manager',
          fullName: 'M01 W2 account manager',
          username: 'm01-w2-acc002-account-manager',
          passwordHash: '',
          roleId: 'm01-w2-acc002-account-manager-role',
        ),
        currentRole: 'M01 W2 account manager',
        permissions: const <AppPermission>{
          AppPermission.accountingView,
          AppPermission.accountingManage,
        },
        rememberLogin: false,
      );

      await tester.pumpWidget(MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const [Locale('en'), Locale('ar')],
        home: AccountingPage(store: store),
      ));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(
        tester.element(find.byType(AccountingPage)),
      );
      await tester.tap(find.text('Accounting operations'));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.text(tr.text('chart_of_accounts')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      final accountTitle = find.text('${account.code} • ${account.name}');
      final accountTile = find.ancestor(
        of: accountTitle,
        matching: find.byType(ListTile),
      );
      final accountMenu = find.descendant(
        of: accountTile,
        matching: find.byWidgetPredicate(
          (widget) => widget is PopupMenuButton<String>,
        ),
      );
      await tester.tap(accountMenu);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.text(tr.text('edit')).last);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      final fields = find.byType(TextField);
      await tester.enterText(fields.at(0), 'M01-W2-ACC002-NEW');
      await tester.enterText(fields.at(1), 'M01 W2 account after edit');
      await tester.tap(find.text(tr.text('save')).last);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      final database = SqliteMigrationManager.database!;
      final edited = await database.customSelect(
        'SELECT id, code, name, is_postable FROM accounts WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(account.id)],
      ).getSingle();
      expect(edited.read<String>('id'), account.id);
      expect(edited.read<String>('code'), 'M01-W2-ACC002-NEW');
      expect(edited.read<String>('name'), 'M01 W2 account after edit');
      expect(edited.read<int>('is_postable'), 1);

      final entryId = await AccountingService.postVoucherPayment(
        database: database,
        voucherType: 'receipt',
        voucherId: 'm01-w2-acc002-voucher',
        voucherNo: 'M01-W2-ACC002-VOUCHER',
        date: DateTime.utc(2038, 4, 12),
        amount: 67,
        paymentMethod: 'other',
        partyId: 'm01-w2-acc002-customer',
        partyName: 'M01 W2 account edit customer',
      );
      expect(entryId, isNotEmpty);

      final postedPaymentLine = await database.customSelect(
        '''
        SELECT je.status, je.reference_type, jl.account_id, jl.account_code,
               jl.account_name, jl.debit, pa.account_id AS payment_account_id
        FROM journal_entries je
        JOIN journal_lines jl ON jl.entry_id = je.id
        JOIN payment_accounts pa
          ON pa.account_id = jl.account_id AND pa.name = ?
        WHERE je.id = ?
        ''',
        variables: <Variable<Object>>[
          const Variable<String>('M01 W2 account edit payment route'),
          Variable<String>(entryId),
        ],
      ).getSingle();
      expect(postedPaymentLine.read<String>('status'), 'posted');
      expect(postedPaymentLine.read<String>('reference_type'), 'receipt_voucher');
      expect(postedPaymentLine.read<String>('account_id'), account.id);
      expect(postedPaymentLine.read<String>('payment_account_id'), account.id);
      expect(
        postedPaymentLine.read<String>('account_code'),
        'M01-W2-ACC002-NEW',
      );
      expect(
        postedPaymentLine.read<String>('account_name'),
        'M01 W2 account after edit',
      );
      expect((postedPaymentLine.read<num>('debit')).toDouble(), 67);
    },
  );
}
