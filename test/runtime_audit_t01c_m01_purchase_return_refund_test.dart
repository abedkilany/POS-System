import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/models/purchase_item.dart';
import 'package:ventio/models/sensitive_action.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'purchase-return cash collection rounds a partial request and caps the last receipt',
    () async {
      final store = await support.readyPhase5SqliteStore();
      final database = SqliteMigrationManager.database!;
      final identity = store.runtime.identity;
      final deviceId = store.sync.deviceId;
      const drawerCode = 'M01-RETURN-REFUND';
      await AccountingService.createCashLocation(
        name: 'M01 purchase-return refund drawer',
        type: 'cash_drawer',
        code: drawerCode,
        isDefault: true,
        storeId: identity.storeId,
        branchId: identity.branchId,
        deviceId: deviceId,
      );
      final drawer = await database.customSelect(
        "SELECT id, account_id FROM cash_locations "
        "WHERE code = 'M01-RETURN-REFUND' AND deleted_at = ''",
      ).getSingle();
      final drawerId = drawer.read<String>('id');
      final cashAccount = drawer.read<String>('account_id');
      await AccountingService.recordOpeningCashLocationBalance(
        cashLocationId: drawerId,
        amount: 100,
        storeId: identity.storeId,
        branchId: identity.branchId,
      );
      await AccountingService.openCashDrawer(
        authorization: store,
        drawerNo: drawerCode,
        openingBalance: 100,
        cashLocationId: drawerId,
        openedBy: 'M01 owner',
        openedByUserId: store.security.activeUser!.id,
        storeId: identity.storeId,
        branchId: identity.branchId,
        deviceId: deviceId,
      );
      final drawerSession = await database.customSelect(
        "SELECT id FROM cash_drawer_sessions WHERE cash_location_id = ? "
        "AND status = 'open'",
        variables: [Variable<String>(drawerId)],
      ).getSingle();
      final drawerSessionId = drawerSession.read<String>('id');

      const productId = 'm01-refund-product';
      const supplierId = 'm01-refund-supplier';
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: productId,
          code: 'M01-REFUND',
          stock: 0,
          cost: 4,
        ),
      );
      final purchase = await store.commerce.createPurchase(
        supplierId: supplierId,
        supplierName: 'M01 refund supplier',
        receiveNow: true,
        paymentStatus: 'credit',
        paymentMethod: 'Credit',
        items: const [
          PurchaseItem(
            productId: productId,
            productName: 'Coffee',
            quantity: 10,
            unitCost: 4,
          ),
        ],
      );
      expect(
        await store.security.authorizeSensitiveAction(
          action: SensitiveAction.purchaseReverse,
          password: 'OwnerPass123',
        ),
        isTrue,
      );
      final returned = await store.commerce.createPurchaseReturn(
        sourcePurchaseId: purchase.id,
        items: [
          PurchaseItem(
            sourceLineId: purchase.items.single.lineId,
            productId: productId,
            productName: 'Coffee',
            quantity: 10,
            unitCost: 4,
          ),
        ],
        reason: 'M01 supplier return fixture',
      );
      final suppliersAccount = await AccountingService.resolveAccountRole(
        'accounts_payable',
      );

      Future<double> collect(String key, double amount) =>
          store.commerce.refundPurchaseReturnCash(
            purchaseReturnId: returned.id,
            amount: amount,
            idempotencyKey: key,
            date: DateTime.utc(2037, 4, 9),
          );

      Future<int> refundRows(String query, [String? id]) async {
        final row = await database.customSelect(
          query,
          variables: id == null ? [] : [Variable<String>(id)],
        ).getSingle();
        return row.read<int>('total');
      }

      final cashBeforeMalformed = await database.customSelect(
        'SELECT current_balance FROM cash_locations WHERE id = ?',
        variables: [Variable<String>(drawerId)],
      ).getSingle();
      final ledgerBeforeMalformed = await refundRows(
        "SELECT COUNT(*) AS total FROM cash_ledger_transactions "
        "WHERE reference_type = 'purchase_return_refund' "
        "AND reference_id LIKE ? AND deleted_at = ''",
        '${returned.id}:%',
      );
      final journalsBeforeMalformed = await refundRows(
        "SELECT COUNT(*) AS total FROM journal_entries "
        "WHERE reference_type = 'purchase_return_refund' "
        "AND reference_id LIKE ? AND deleted_at = ''",
        '${returned.id}:%',
      );
      final compatibilityBeforeMalformed = await refundRows(
        "SELECT COUNT(*) AS total FROM account_transactions "
        "WHERE transaction_type = 'paymentReversal' AND reference_id = ? "
        "AND deleted_at = ''",
        returned.id,
      );
      final receiptsBeforeMalformed = await refundRows(
        "SELECT COUNT(*) AS total FROM settings "
        "WHERE key LIKE 'purchase_return_refund_intent_v1_%'",
      );

      await expectLater(
        collect('malformed-nan', double.nan),
        throwsArgumentError,
      );
      await expectLater(
        collect('malformed-infinity', double.infinity),
        throwsArgumentError,
      );
      final cashAfterMalformed = await database.customSelect(
        'SELECT current_balance FROM cash_locations WHERE id = ?',
        variables: [Variable<String>(drawerId)],
      ).getSingle();
      expect(cashAfterMalformed.read<double>('current_balance'),
          cashBeforeMalformed.read<double>('current_balance'));
      expect(
        await refundRows(
          "SELECT COUNT(*) AS total FROM cash_ledger_transactions "
          "WHERE reference_type = 'purchase_return_refund' "
          "AND reference_id LIKE ? AND deleted_at = ''",
          '${returned.id}:%',
        ),
        ledgerBeforeMalformed,
      );
      expect(
        await refundRows(
          "SELECT COUNT(*) AS total FROM journal_entries "
          "WHERE reference_type = 'purchase_return_refund' "
          "AND reference_id LIKE ? AND deleted_at = ''",
          '${returned.id}:%',
        ),
        journalsBeforeMalformed,
      );
      expect(
        await refundRows(
          "SELECT COUNT(*) AS total FROM account_transactions "
          "WHERE transaction_type = 'paymentReversal' AND reference_id = ? "
          "AND deleted_at = ''",
          returned.id,
        ),
        compatibilityBeforeMalformed,
      );
      expect(
        await refundRows(
          "SELECT COUNT(*) AS total FROM settings "
          "WHERE key LIKE 'purchase_return_refund_intent_v1_%'",
        ),
        receiptsBeforeMalformed,
      );

      expect(
        await store.commerce.refundablePurchaseReturnCashAmount(returned.id),
        40,
      );
      // In six-place precision, 12.3456787 rounds to 12.345679.
      expect(await collect('partial', 12.3456787), closeTo(12.345679, 1e-9));
      expect(
        await store.commerce.refundablePurchaseReturnCashAmount(returned.id),
        closeTo(27.654321, 1e-9),
      );
      expect(await collect('last', 90), closeTo(27.654321, 1e-9));
      expect(
        await store.commerce.refundablePurchaseReturnCashAmount(returned.id),
        0,
      );

      final firstReference = '${returned.id}:partial';
      final lastReference = '${returned.id}:last';
      final references = [
        Variable<String>(firstReference),
        Variable<String>(lastReference),
      ];
      final receipts = await database.customSelect('''
        SELECT reference_id, amount, cash_location_id, cash_drawer_session_id,
               direction, party_id
        FROM cash_ledger_transactions
        WHERE reference_type = 'purchase_return_refund'
          AND reference_id IN (?, ?) AND deleted_at = '' AND reversal_of_id = ''
      ''', variables: references).get();
      expect(receipts, hasLength(2));
      for (final (reference, amount) in [
        (firstReference, 12.345679),
        (lastReference, 27.654321),
      ]) {
        final receipt = receipts.singleWhere(
          (row) => row.data['reference_id'] == reference,
        );
        expect(receipt.data['amount'], closeTo(amount, 1e-9));
        expect(receipt.data['cash_location_id'], drawerId);
        expect(receipt.data['cash_drawer_session_id'], drawerSessionId);
        expect(receipt.data['direction'], 'in');
        expect(receipt.data['party_id'], supplierId);

        final lines = await database.customSelect('''
          SELECT jl.account_id, jl.debit, jl.credit
          FROM journal_entries je
          JOIN journal_lines jl ON jl.entry_id = je.id
          WHERE je.reference_type = 'purchase_return_refund'
            AND je.reference_id = ? AND je.deleted_at = '' AND je.status = 'posted'
          ORDER BY jl.line_no
        ''', variables: [Variable<String>(reference)]).get();
        expect(lines, hasLength(2));
        expect(lines.first.data['account_id'], cashAccount);
        expect(lines.first.data['debit'], closeTo(amount, 1e-9));
        expect(lines.first.data['credit'], 0);
        expect(lines.last.data['account_id'], suppliersAccount);
        expect(lines.last.data['debit'], 0);
        expect(lines.last.data['credit'], closeTo(amount, 1e-9));
      }
      final balance = await database.customSelect(
        'SELECT current_balance FROM cash_locations WHERE id = ?',
        variables: [Variable<String>(drawerId)],
      ).getSingle();
      expect(balance.data['current_balance'], closeTo(140, 1e-9));
    },
  );
}
