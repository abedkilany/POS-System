import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/accounting/accounting_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/supplier.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Future<int> _count(String sql, String supplierId) async {
  final row = await SqliteMigrationManager.database!.customSelect(
    sql,
    variables: <Variable<Object>>[Variable<String>(supplierId)],
  ).getSingle();
  return row.read<int>('n');
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'AUD-T01C-M01-W3-SUP005-INVALID-BOUNDARY: supplier ledger with no activity shows an empty result and zero balance',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const supplierId = 'm01-w3-sup005-empty-ledger';
      final store = (await tester.runAsync(() async {
        final ready = await support.readyPhase5SqliteStore();
        await ready.commerce.addOrUpdateSupplier(const Supplier(
          id: supplierId,
          name: 'W3 Empty Ledger Supplier',
          phone: '555-0511',
          address: 'W3 Empty Ledger Road',
          notes: '',
        ));
        const permissions = <String>{AppPermission.accountingView};
        await ready.security.applySessionUser(
          activeUser: const AppUser(
            id: 'm01-w3-sup005-empty-viewer',
            fullName: 'W3 Empty Ledger Viewer',
            username: 'm01-w3-sup005-empty-viewer',
            roleId: 'm01-w3-sup005-empty-viewer',
            passwordHash: '',
            extraPermissions: permissions,
          ),
          currentRole: 'W3 Empty Ledger Viewer',
          permissions: permissions,
          rememberLogin: false,
        );
        return ready;
      }))!;

      await tester.pumpWidget(MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
        home: Scaffold(body: AccountingPage(store: store)),
      ));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.text('Suppliers').last);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.text('W3 Empty Ledger Supplier'), findsOneWidget);

      final tr = AppLocalizations.of(tester.element(find.byType(AccountingPage)));
      final ledgerButton = find.text(tr.text('account_ledger')).first;
      await tester.tap(ledgerButton);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      expect(find.text('W3 Empty Ledger Supplier'), findsWidgets);
      expect(find.text(tr.text('no_account_transactions')), findsOneWidget);
      expect(
        store.accounting.accountBalance('supplier', supplierId).abs(),
        lessThan(0.0001),
      );
      expect(
        await tester.runAsync(() => _count(
              "SELECT COUNT(*) AS n FROM purchases "
              "WHERE supplier_id = ? AND deleted_at = ''",
              supplierId,
            )),
        0,
      );
      expect(
        await tester.runAsync(() => _count(
              "SELECT COUNT(*) AS n FROM payment_vouchers "
              "WHERE supplier_id = ? AND deleted_at = ''",
              supplierId,
            )),
        0,
      );
      expect(tester.takeException(), isNull);
    },
  );
}
