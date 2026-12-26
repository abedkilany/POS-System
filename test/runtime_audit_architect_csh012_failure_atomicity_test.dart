import 'dart:convert';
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

class _RejectedReceiptPrintPlatform extends PrintingPlatform {
  int calls = 0;
  String? dispatchedName;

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
    dispatchedName = name;
    throw StateError('M01 W3 injected receipt dispatch rejection');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('Only cash receipt dispatch is observed.');
}

Future<void> _setReceiptActor(AppStore store) async {
  const permissions = <String>{
    AppPermission.customersView,
    AppPermission.customersLedgerView,
    AppPermission.customersPaymentManage,
    AppPermission.cashBoxManage,
  };
  await store.security.applySessionUser(
    activeUser: const AppUser(
      id: 'm01-w3-csh012-failure-operator',
      fullName: 'W3 Failure Receipt Operator',
      username: 'm01-w3-csh012-failure-operator',
      roleId: 'm01-w3-csh012-failure-operator',
      passwordHash: '',
      extraPermissions: permissions,
    ),
    currentRole: 'W3 Failure Receipt Operator',
    permissions: permissions,
    rememberLogin: false,
  );
}

Future<List<Map<String, dynamic>>> _queryRows(
  String sql, [
  List<Variable<Object>> variables = const <Variable<Object>>[],
]) async {
  final rows = await SqliteMigrationManager.database!
      .customSelect(sql, variables: variables)
      .get();
  return rows.map((row) => row.data).toList(growable: false);
}

Future<String> _failureStateSnapshot(
  String customerId,
  String locationCode,
) async {
  final db = SqliteMigrationManager.database!;
  final tables = <String, String>{
    'account_transactions': "SELECT * FROM account_transactions WHERE account_id = '$customerId' ORDER BY id",
    'cash_ledger_transactions': "SELECT * FROM cash_ledger_transactions WHERE party_id = '$customerId' ORDER BY id",
    'receipt_vouchers': "SELECT * FROM receipt_vouchers WHERE customer_id = '$customerId' ORDER BY id",
    'cash_location': "SELECT * FROM cash_locations WHERE code = '$locationCode' ORDER BY id",
    'sync_events': 'SELECT * FROM sync_events ORDER BY id',
    'pending_sync_changes': 'SELECT * FROM pending_sync_changes ORDER BY id',
    'sync_queue': 'SELECT * FROM sync_queue ORDER BY id',
  };
  final snapshot = <String, List<Map<String, dynamic>>>{};
  for (final entry in tables.entries) {
    final rows = await db.customSelect(entry.value).get();
    snapshot[entry.key] = rows.map((row) => row.data).toList(growable: false);
  }
  return jsonEncode(snapshot);
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'rejected cash receipt print leaves its persisted voucher and ledger unchanged',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = (await tester.runAsync(() async {
        final ready = await support.readyPhase5SqliteStore();
        await ready.commerce.addOrUpdateCustomer(Customer(
          id: 'm01-w3-csh012-failure-customer',
          name: 'W3 Failure Receipt Customer',
          phone: '555-1214',
          address: 'W3 Failure Receipt Lane',
        ));
        await ready.catalog.addOrUpdateProduct(Product(
          id: 'm01-w3-csh012-failure-product',
          code: 'W3-CSH012-FAILURE',
          name: 'W3 Failure Receipt Product',
          price: 30,
          cost: 12,
          stock: 5,
          category: 'Audit',
        ));
        await ready.commerce.createSale(
          customerId: 'm01-w3-csh012-failure-customer',
          customerName: 'W3 Failure Receipt Customer',
          paymentMethod: 'Credit',
          paymentStatus: 'credit',
          items: const <SaleItem>[
            SaleItem(
              productId: 'm01-w3-csh012-failure-product',
              productName: 'W3 Failure Receipt Product',
              unitPrice: 30,
              quantity: 1,
            ),
          ],
        );
        await _setReceiptActor(ready);
        await AccountingService.createCashLocation(
          name: 'W3 failure receipt drawer',
          type: 'cash_drawer',
          code: 'W3-CSH012-FAILURE-DRAWER',
          isDefault: false,
          storeId: ready.runtime.identity.storeId,
          branchId: ready.runtime.identity.branchId,
          deviceId: ready.sync.deviceId,
          createdBy: 'W3 Failure Receipt Operator',
        );
        final location = await SqliteMigrationManager.database!.customSelect(
          "SELECT id FROM cash_locations "
          "WHERE code = 'W3-CSH012-FAILURE-DRAWER' AND deleted_at = ''",
        ).getSingle();
        final locationId = location.read<String>('id');
        await AccountingService.openCashDrawer(
          authorization: ready,
          drawerNo: 'W3-CSH012-FAILURE',
          openingBalance: 0,
          cashLocationId: locationId,
          openedBy: 'W3 Failure Receipt Operator',
          openedByUserId: ready.security.activeUser!.id,
          storeId: ready.runtime.identity.storeId,
          branchId: ready.runtime.identity.branchId,
          deviceId: ready.sync.deviceId,
        );
        await ready.accounting.settleAccountPayment(
          accountType: 'customer',
          accountId: 'm01-w3-csh012-failure-customer',
          accountName: 'W3 Failure Receipt Customer',
          amount: 7.5,
          paymentMethod: 'Cash',
          referenceNo: 'W3-CSH012-FAILURE-RECEIPT',
          notes: 'receipt print failure fixture',
          idempotencyKey: 'm01-w3-csh012-failure-payment',
        );
        return ready;
      }))!;

      final observer = _RejectedReceiptPrintPlatform();
      final previous = PrintingPlatform.instance;
      PrintingPlatform.instance = observer;
      addTearDown(() => PrintingPlatform.instance = previous);

      await tester.pumpWidget(MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
        home: Scaffold(body: CustomersPage(store: store)),
      ));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(
        tester.element(find.byType(CustomersPage)),
      );
      final customerTile = find.ancestor(
        of: find.text('W3 Failure Receipt Customer').first,
        matching: find.byType(ListTile),
      );
      final ledgerButton = find.descendant(
        of: customerTile,
        matching: find.byTooltip(tr.text('account_ledger')),
      );
      await tester.tap(ledgerButton);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final receiptButton = find.byTooltip('Print receipt');
      expect(receiptButton, findsOneWidget);

      final beforeState = (await tester.runAsync(
        () => _failureStateSnapshot(
          'm01-w3-csh012-failure-customer',
          'W3-CSH012-FAILURE-DRAWER',
        ),
      ))!;
      final receiptTransactions = (await tester.runAsync(
        () => _queryRows(
          "SELECT * FROM account_transactions WHERE account_type = 'customer' "
          "AND account_id = 'm01-w3-csh012-failure-customer' "
          "AND transaction_type = 'paymentReceived' AND deleted_at = '' ORDER BY id",
        ),
      ))!;
      expect(receiptTransactions, hasLength(1));
      final accountReceipt = receiptTransactions.single;
      final accountTransactionId = accountReceipt['id'] as String;
      const suffix = '-customer-account-payment';
      expect(accountTransactionId, endsWith(suffix));
      final voucherId = accountTransactionId.substring(
        0,
        accountTransactionId.length - suffix.length,
      );
      final exactVoucherRows = (await tester.runAsync(
        () => _queryRows(
          "SELECT * FROM receipt_vouchers WHERE id = '$voucherId' "
          "AND customer_id = 'm01-w3-csh012-failure-customer' AND deleted_at = ''",
        ),
      ))!;
      final exactCashRows = (await tester.runAsync(
        () => _queryRows(
          "SELECT * FROM cash_ledger_transactions WHERE party_id = 'm01-w3-csh012-failure-customer' "
          "AND reference_type = 'receipt_voucher' AND reference_id = '$voucherId' "
          "AND deleted_at = ''",
        ),
      ))!;
      expect(exactVoucherRows, hasLength(1));
      expect(exactVoucherRows.single['status'], 'posted');
      expect(exactVoucherRows.single['amount'], 7.5);
      expect(exactCashRows, hasLength(1));
      expect(exactCashRows.single['amount'], 7.5);
      expect(exactCashRows.single['type'], 'receipt');
      expect(exactCashRows.single['direction'], 'in');
      expect(exactCashRows.single['reference_type'], 'receipt_voucher');
      expect(exactCashRows.single['reference_id'], voucherId);
      expect(accountReceipt['reference_id'], voucherId);
      final accountBalanceBefore = store.accounting.accountBalance(
        'customer',
        'm01-w3-csh012-failure-customer',
      );

      final selectedReceiptTile = find.ancestor(
        of: find.textContaining(accountReceipt['reference_no'] as String),
        matching: find.byType(ListTile),
      );
      final selectedPrintButton = find.descendant(
        of: selectedReceiptTile,
        matching: find.byTooltip('Print receipt'),
      );
      expect(selectedPrintButton, findsOneWidget);
      await tester.tap(selectedPrintButton);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      expect(observer.calls, 1);
      expect(observer.dispatchedName, exactCashRows.single['reference_number']);
      expect(
        await tester.runAsync(
          () => _failureStateSnapshot(
            'm01-w3-csh012-failure-customer',
            'W3-CSH012-FAILURE-DRAWER',
          ),
        ),
        beforeState,
      );
      expect(
        store.accounting.accountBalance(
          'customer',
          'm01-w3-csh012-failure-customer',
        ),
        accountBalanceBefore,
      );
      expect(
        find.textContaining('Could not print receipt: Bad state: M01 W3 injected receipt dispatch rejection'),
        findsOneWidget,
      );
      expect(
        find.textContaining(accountReceipt['reference_no'] as String),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );
}
