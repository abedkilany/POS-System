import 'package:drift/drift.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/cash/cash_page.dart';
import 'package:ventio/models/purchase_item.dart';
import 'package:ventio/models/sensitive_action.dart';

import 'app_store_workflow_test.dart' as cashFixture;
import 'phase5_manufacturing_transfer_test.dart' as support;

Widget _wrap(Widget child) => MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const [Locale('en'), Locale('ar')],
      home: Scaffold(body: child),
    );

Future<(AppStore, String)> _seedRefundablePurchaseReturn() async {
  final store = await support.readyPhase5SqliteStore();
  await cashFixture.seedOpenCashDrawerForStore(store);
  const productId = 'audit-r12-w3-purchase-refund-product';
  await store.catalog.addOrUpdateProduct(support.phase5Product(
    id: productId,
    code: 'AUD-R12-W3-PUR-REFUND',
    name: 'R12 purchase return refund probe',
    stock: 0,
    price: 10,
    cost: 4,
  ));
  final purchase = await store.commerce.createPurchase(
    supplierId: 'audit-r12-w3-purchase-refund-supplier',
    supplierName: 'R12 purchase return refund supplier',
    receiveNow: true,
    paymentStatus: 'credit',
    paymentMethod: 'Credit',
    items: const <PurchaseItem>[
      PurchaseItem(
        productId: productId,
        productName: 'R12 purchase return refund probe',
        quantity: 10,
        unitCost: 4,
      ),
    ],
  );
  final authorized = await store.security.authorizeSensitiveAction(
    action: SensitiveAction.purchaseReverse,
    password: 'OwnerPass123',
  );
  expect(authorized, isTrue);
  final returned = await store.commerce.createPurchaseReturn(
    sourcePurchaseId: purchase.id,
    items: <PurchaseItem>[
      PurchaseItem(
        sourceLineId: purchase.items.single.lineId,
        productId: productId,
        productName: 'R12 purchase return refund probe',
        quantity: 10,
        unitCost: 4,
      ),
    ],
    reason: 'R12 W3 refund request key witness',
  );
  return (store, returned.id);
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'R12-A02-W3 retains refund key on retry and rotates after success',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final (store, returnId) = await _seedRefundablePurchaseReturn();
      const retryNotes = 'stable retry witness';
      final firstKey = cashPurchaseReturnRefundRequestKeys.keyForIntent(
        deviceId: store.runtime.identity.deviceId,
        branchId: store.runtime.identity.branchId,
        purchaseReturnId: returnId,
        amount: 15,
        notes: retryNotes,
      );
      final database = SqliteMigrationManager.database!;
      await database.customStatement('''
        CREATE TRIGGER audit_r12_w3_cash_refund_retry_failure
        BEFORE INSERT ON cash_ledger_transactions
        WHEN NEW.reference_type = 'purchase_return_refund'
        BEGIN
          SELECT RAISE(ABORT, 'injected ambiguous refund failure');
        END
      ''');

      await tester.pumpWidget(_wrap(CashPage(store: store)));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      Future<void> submitRefund() async {
        await tester.tap(
          find.widgetWithText(OutlinedButton, 'Purchase return refund'),
        );
        await tester.pumpAndSettle(const Duration(milliseconds: 100));
        final dialog = find.byType(AlertDialog);
        final fields = find.descendant(
          of: dialog,
          matching: find.byType(TextField),
        );
        await tester.enterText(fields.first, '15.00');
        await tester.enterText(fields.last, retryNotes);
        await tester.tap(find.widgetWithText(FilledButton, 'Post refund'));
        await tester.pumpAndSettle(const Duration(milliseconds: 100));
      }

      await submitRefund();
      await database.customStatement(
        'DROP TRIGGER audit_r12_w3_cash_refund_retry_failure',
      );
      await submitRefund();

      final firstRefund = await database.customSelect(
        '''
        SELECT idempotency_key FROM cash_ledger_transactions
        WHERE type = 'supplier_refund' AND reference_type = 'purchase_return_refund'
          AND reference_id LIKE ? AND deleted_at = ''
        ''',
        variables: <Variable<Object>>[Variable<String>('$returnId:%')],
      ).getSingle();
      expect(firstRefund.data['idempotency_key'], firstKey);

      // A fresh confirmation with identical fields is a new intent.
      await submitRefund();
      final refundKeys = await database.customSelect(
        '''
        SELECT idempotency_key FROM cash_ledger_transactions
        WHERE type = 'supplier_refund' AND reference_type = 'purchase_return_refund'
          AND reference_id LIKE ? AND deleted_at = ''
        ''',
        variables: <Variable<Object>>[Variable<String>('$returnId:%')],
      ).get();
      expect(refundKeys, hasLength(2));
      expect(refundKeys.map((row) => row.data['idempotency_key']).toSet(),
          hasLength(2));
      expect(
        refundKeys.any((row) => row.data['idempotency_key'] == firstKey),
        isTrue,
      );
      expect(tester.takeException(), isNull);
    },
  );
}
