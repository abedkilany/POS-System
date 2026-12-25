import 'dart:async';
import 'dart:typed_data';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/src/callback.dart';
import 'package:printing/src/interface.dart';
import 'package:printing/src/output_type.dart';
import 'package:printing/src/printer.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/customers/customers_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/customer.dart';
import 'package:ventio/models/product.dart';
import 'package:ventio/models/sale_item.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

class _CashReceiptPrintObserver extends PrintingPlatform {
  int calls = 0;
  final outputs = <Uint8List>[];
  Completer<void>? barrier;

  @override
  Future<bool> layoutPdf(
    Printer? printer,
    LayoutCallback onLayout,
    String name,
    PdfPageFormat format,
    bool dynamicLayout,
    bool usePrinterSettings,
    OutputType outputType,
    bool forceCustomPrintPaper,
    bool windowsModernDialog,
  ) async {
    calls += 1;
    final held = barrier;
    if (held != null) await held.future;
    outputs.add(await onLayout(format));
    return true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('Only cash receipt dispatch is observed.');
}

Widget _page(AppStore store) => MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
      home: Scaffold(body: CustomersPage(store: store)),
    );

Future<void> _setReceiptActor(AppStore store, {required bool canPrint}) async {
  final permissions = <String>{AppPermission.customersView};
  if (canPrint) {
    permissions.addAll(<String>{
      AppPermission.customersLedgerView,
      AppPermission.customersPaymentManage,
      AppPermission.cashBoxManage,
    });
  }
  await store.security.applySessionUser(
    activeUser: AppUser(
      id: canPrint ? 'm01-w3-csh012-receipt-operator' : 'm01-w3-csh012-viewer',
      fullName: canPrint ? 'W3 Receipt Operator' : 'W3 Receipt Viewer',
      username: canPrint ? 'm01-w3-csh012-receipt-operator' : 'm01-w3-csh012-viewer',
      roleId: canPrint ? 'm01-w3-csh012-receipt-operator' : 'm01-w3-csh012-viewer',
      passwordHash: '',
      extraPermissions: permissions,
    ),
    currentRole: canPrint ? 'W3 Receipt Operator' : 'W3 Receipt Viewer',
    permissions: permissions,
    rememberLogin: false,
  );
}

Future<int> _cashReceiptsForCustomer(String customerId) async {
  final row = await SqliteMigrationManager.database!.customSelect(
    "SELECT COUNT(*) AS n FROM cash_ledger_transactions "
    "WHERE party_id = ? AND type = 'receipt' AND deleted_at = ''",
    variables: <Variable<Object>>[Variable<String>(customerId)],
  ).getSingle();
  return row.read<int>('n');
}

Future<double> _cashReceiptAmountForCustomer(String customerId) async {
  final row = await SqliteMigrationManager.database!.customSelect(
    "SELECT COALESCE(SUM(amount), 0) AS amount FROM receipt_vouchers "
    "WHERE customer_id = ? AND deleted_at = '' AND status = 'posted'",
    variables: <Variable<Object>>[Variable<String>(customerId)],
  ).getSingle();
  return row.read<double>('amount');
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  // AUD-T01C-M01-W3-CSH012-NORMAL
  // AUD-T01C-M01-W3-CSH012-PERMISSIONS
  // AUD-T01C-M01-W3-CSH012-CALCULATION
  // AUD-T01C-M01-W3-CSH012-PHYSICAL_READS_WRITES
  // AUD-T01C-M01-W3-CSH012-RETRY_IDEMPOTENCY
  // AUD-T01C-M01-W3-CSH012-CONCURRENCY
  testWidgets(
    'customer ledger receipt prints the selected cash voucher without changing the persisted cash ledger',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = (await tester.runAsync(() async {
        final ready = await support.readyPhase5SqliteStore();
        await ready.commerce.addOrUpdateCustomer(Customer(
          id: 'm01-w3-csh012-customer',
          name: 'W3 Receipt Customer',
          phone: '555-1212',
          address: 'W3 Receipt Lane',
        ));
        await ready.catalog.addOrUpdateProduct(Product(
          id: 'm01-w3-csh012-product',
          code: 'W3-CSH012',
          name: 'W3 Receipt Product',
          price: 30,
          cost: 12,
          stock: 5,
          category: 'Audit',
        ));
        final sale = await ready.commerce.createSale(
          customerId: 'm01-w3-csh012-customer',
          customerName: 'W3 Receipt Customer',
          paymentMethod: 'Credit',
          paymentStatus: 'credit',
          items: const <SaleItem>[
            SaleItem(
              productId: 'm01-w3-csh012-product',
              productName: 'W3 Receipt Product',
              unitPrice: 30,
              quantity: 1,
            ),
          ],
        );
        await _setReceiptActor(ready, canPrint: true);
        await AccountingService.createCashLocation(
          name: 'W3 receipt drawer',
          type: 'cash_drawer',
          code: 'W3-CSH012-DRAWER',
          isDefault: false,
          storeId: ready.runtime.identity.storeId,
          branchId: ready.runtime.identity.branchId,
          deviceId: ready.sync.deviceId,
          createdBy: 'W3 Receipt Operator',
        );
        final location = await SqliteMigrationManager.database!.customSelect(
          "SELECT id FROM cash_locations WHERE code = ? AND deleted_at = ''",
          variables: const <Variable<Object>>[
            Variable<String>('W3-CSH012-DRAWER'),
          ],
        ).getSingle();
        final locationId = location.read<String>('id');
        await AccountingService.openCashDrawer(
          authorization: ready,
          drawerNo: 'W3-CSH012',
          openingBalance: 0,
          cashLocationId: locationId,
          openedBy: 'W3 Receipt Operator',
          openedByUserId: ready.security.activeUser!.id,
          storeId: ready.runtime.identity.storeId,
          branchId: ready.runtime.identity.branchId,
          deviceId: ready.sync.deviceId,
        );
        await ready.accounting.settleAccountPayment(
          accountType: 'customer',
          accountId: 'm01-w3-csh012-customer',
          accountName: 'W3 Receipt Customer',
          amount: 7.5,
          paymentMethod: 'Cash',
          referenceNo: 'W3-CSH012-RECEIPT',
          notes: 'receipt print behavior',
          idempotencyKey: 'm01-w3-csh012-payment',
        );
        expect(sale.total, 30);
        expect(ready.accounting.accountBalance(
            'customer', 'm01-w3-csh012-customer'), 22.5);
        return ready;
      }))!;

      final observer = _CashReceiptPrintObserver();
      final previous = PrintingPlatform.instance;
      PrintingPlatform.instance = observer;
      addTearDown(() => PrintingPlatform.instance = previous);

      await tester.runAsync(() => _setReceiptActor(store, canPrint: false));
      await tester.pumpWidget(_page(store));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(CustomersPage)));
      final customer = find.text('W3 Receipt Customer').first;
      final customerTile = find.ancestor(
        of: customer,
        matching: find.byType(ListTile),
      );
      expect(
        find.descendant(
          of: customerTile,
          matching: find.byTooltip(tr.text('account_ledger')),
        ),
        findsNothing,
      );
      await tester.runAsync(() => _setReceiptActor(store, canPrint: true));
      await tester.pumpWidget(_page(store));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final ledgerButton = find.descendant(
        of: customerTile,
        matching: find.byTooltip(tr.text('account_ledger')),
      );
      expect(ledgerButton, findsOneWidget);
      await tester.tap(ledgerButton);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final receiptButton = find.byTooltip('Print receipt');
      expect(receiptButton, findsOneWidget);
      expect(await tester.runAsync(
          () => _cashReceiptsForCustomer('m01-w3-csh012-customer')), 1);
      expect(await tester.runAsync(
          () => _cashReceiptAmountForCustomer('m01-w3-csh012-customer')), 7.5);

      await tester.tap(receiptButton);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(observer.calls, 1);
      expect(observer.outputs, hasLength(1));
      expect(String.fromCharCodes(observer.outputs.single), startsWith('%PDF-'));
      expect(observer.outputs.single.length, greaterThan(400));

      await tester.tap(receiptButton);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(observer.calls, 2);
      expect(observer.outputs, hasLength(2));

      observer.barrier = Completer<void>();
      await tester.tap(receiptButton);
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(receiptButton);
      await tester.pump(const Duration(milliseconds: 100));
      expect(observer.calls, 4);
      observer.barrier!.complete();
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(observer.outputs, hasLength(4));
      expect(await tester.runAsync(
          () => _cashReceiptsForCustomer('m01-w3-csh012-customer')), 1);
      expect(await tester.runAsync(
          () => _cashReceiptAmountForCustomer('m01-w3-csh012-customer')), 7.5);
      expect(tester.takeException(), isNull);
    },
  );
}
