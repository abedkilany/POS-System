import 'package:drift/drift.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/utils/currency_utils.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/accounting/accounting_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/product.dart';
import 'package:ventio/models/purchase_item.dart';
import 'package:ventio/models/supplier.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Widget _page(AppStore store) => MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
      home: AccountingPage(store: store),
    );

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  // AUD-T01C-M01-W3-SUP005-CALCULATION-PARTIAL-SETTLEMENT
  // AUD-T01C-M01-W3-SUP005-NORMAL-LEDGER-VIEW
  // AUD-T01C-M01-W3-SUP005-PHYSICAL-READS-WRITES
  // AUD-T01C-M01-W3-SUP005-CROSS-MODULE-PARTIAL-SETTLEMENT
  testWidgets(
    'supplier subledger recomputes the due balance after a partial payment',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = (await tester.runAsync(() async {
        final ready = await support.readyPhase5SqliteStore();
        await ready.commerce.addOrUpdateSupplier(Supplier(
          id: 'm01-w3-sup005-partial-supplier',
          name: 'W3 Partial Supplier',
          phone: '555-0515',
          address: 'W3 Partial Road',
          notes: '',
        ));
        await ready.catalog.addOrUpdateProduct(Product(
          id: 'm01-w3-sup005-partial-product',
          code: 'W3-SUP005-PARTIAL',
          name: 'W3 Partial Purchase Item',
          price: 20,
          cost: 10,
          stock: 5,
          category: 'Audit',
        ));
        final purchase = await ready.commerce.createPurchase(
          supplierId: 'm01-w3-sup005-partial-supplier',
          supplierName: 'W3 Partial Supplier',
          paymentStatus: 'credit',
          paymentMethod: 'Credit',
          items: const <PurchaseItem>[
            PurchaseItem(
              productId: 'm01-w3-sup005-partial-product',
              productName: 'W3 Partial Purchase Item',
              quantity: 3,
              unitCost: 18,
            ),
          ],
        );
        expect(
          ready.accounting
              .accountBalance('supplier', 'm01-w3-sup005-partial-supplier')
              .abs(),
          54,
        );
        final persistedPurchase = await SqliteMigrationManager.database!
            .customSelect(
          'SELECT supplier_id, payment_status, status FROM purchases '
          'WHERE id = ? AND deleted_at = \'\'',
          variables: <Variable<Object>>[Variable<String>(purchase.id)],
        ).getSingle();
        expect(persistedPurchase.read<String>('supplier_id'),
            'm01-w3-sup005-partial-supplier');
        expect(persistedPurchase.read<String>('payment_status'), 'credit');
        expect(persistedPurchase.read<String>('status').toLowerCase(),
            'received');
        final persistedPurchaseLines = await SqliteMigrationManager.database!
            .customSelect(
          'SELECT COUNT(*) AS line_count, '
          'COALESCE(SUM(quantity * unit_cost), 0) AS total '
          'FROM purchase_items WHERE purchase_id = ?',
          variables: <Variable<Object>>[Variable<String>(purchase.id)],
        ).getSingle();
        expect(persistedPurchaseLines.read<int>('line_count'), 1);
        expect(persistedPurchaseLines.read<double>('total'), 54);
        await ready.accounting.settleAccountPayment(
          accountType: 'supplier',
          accountId: 'm01-w3-sup005-partial-supplier',
          accountName: 'W3 Partial Supplier',
          amount: 19,
          paymentMethod: 'Bank transfer',
          referenceNo: 'W3-SUP005-PARTIAL-19',
          notes: 'partial settlement fixture',
          idempotencyKey: 'm01-w3-sup005-partial-payment',
        );
        expect(
          ready.accounting
              .accountBalance('supplier', 'm01-w3-sup005-partial-supplier')
              .abs(),
          35,
        );
        await ready.security.applySessionUser(
          activeUser: const AppUser(
            id: 'm01-w3-sup005-partial-accountant',
            fullName: 'W3 Partial Accountant',
            username: 'm01-w3-sup005-partial-accountant',
            roleId: 'm01-w3-sup005-partial-accountant',
            passwordHash: '',
            extraPermissions: <String>{AppPermission.accountingView},
          ),
          currentRole: 'W3 Partial Accountant',
          permissions: <String>{AppPermission.accountingView},
          rememberLogin: false,
        );
        return ready;
      }))!;

      final persistedPayment = await tester.runAsync(() async =>
          SqliteMigrationManager.database!.customSelect(
            "SELECT supplier_id, amount, status FROM payment_vouchers "
            "WHERE idempotency_key = 'm01-w3-sup005-partial-payment' "
            "AND deleted_at = ''",
          ).getSingle());
      expect(persistedPayment!.read<String>('supplier_id'),
          'm01-w3-sup005-partial-supplier');
      expect(persistedPayment.read<double>('amount'), 19);
      expect(persistedPayment.read<String>('status'), 'posted');

      await tester.pumpWidget(_page(store));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.text('Suppliers').last);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.text('W3 Partial Supplier'), findsOneWidget);
      expect(
        find.text(formatUsdReferenceAmount(35, store.runtime.profile)),
        findsOneWidget,
      );
      final ledgerLabel = AppLocalizations.of(
        tester.element(find.byType(AccountingPage)),
      ).text('account_ledger');
      await tester.tap(find.text(ledgerLabel).first);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.text('W3 Partial Supplier'), findsWidgets);
      expect(find.text('W3-SUP005-PARTIAL-19'), findsOneWidget);
      expect(
        find.text(formatUsdReferenceAmount(19, store.runtime.profile)),
        findsOneWidget,
      );
      expect(
        find.text(formatUsdReferenceAmount(35, store.runtime.profile)),
        findsWidgets,
      );
      expect(
        store.accounting
            .accountBalance('supplier', 'm01-w3-sup005-partial-supplier')
            .abs(),
        35,
      );
      expect(tester.takeException(), isNull);
    },
  );
}
