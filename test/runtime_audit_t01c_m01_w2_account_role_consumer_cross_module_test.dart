import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/models/purchase_item.dart';
import 'package:ventio/models/sale_item.dart';

import 'app_store_workflow_test.dart' as cashFixture;
import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M01-W2-ACC005-CROSS-MODULE receipt posting consumes configured receivables role',
    () async {
      final store = await support.readyPhase5SqliteStore();
      final drawerId = await cashFixture.seedOpenCashDrawerForStore(store);
      const productId = 'm01-w2-account-role-consumer-product';
      const customerId = 'm01-w2-account-role-consumer-customer';
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: productId,
          code: 'M01-W2-ACCOUNT-ROLE-CONSUMER',
          stock: 0,
          price: 10,
          cost: 4,
        ),
      );
      await store.commerce.createPurchase(
        supplierId: 'm01-w2-account-role-consumer-supplier',
        supplierName: 'M01 W2 account role consumer supplier',
        receiveNow: true,
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        items: const <PurchaseItem>[
          PurchaseItem(
            productId: productId,
            productName: 'M01 W2 account role consumer product',
            quantity: 4,
            unitCost: 4,
          ),
        ],
      );
      final configuredReceivable = await AccountingService.createAccount(
        code: 'M01-W2-AR-CONSUMER',
        name: 'M01 W2 Configured Customer Receivable',
        type: 'asset',
        normalBalance: 'debit',
      );
      await AccountingService.updateAccountRole(
        roleKey: 'accounts_receivable',
        accountId: configuredReceivable.id,
      );
      expect(
        await AccountingService.resolveAccountRole('accounts_receivable'),
        configuredReceivable.id,
      );

      final sale = await store.commerce.createSale(
        customerId: customerId,
        customerName: 'M01 W2 account role consumer customer',
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        items: const <SaleItem>[
          SaleItem(
            productId: productId,
            productName: 'M01 W2 account role consumer product',
            quantity: 3,
            unitPrice: 10,
          ),
        ],
      );
      const receiptKey = 'm01-w2-account-role-consumer-receipt';
      await store.commerce.settleSalePayment(
        saleId: sale.id,
        amount: 23.45,
        paymentMethod: 'Cash',
        idempotencyKey: receiptKey,
      );

      final db = SqliteMigrationManager.database!;
      final receipt = await db.customSelect(
        'SELECT id, amount, cash_location_id FROM receipt_vouchers WHERE idempotency_key = ?',
        variables: const <Variable<Object>>[Variable<String>(receiptKey)],
      ).getSingle();
      expect(receipt.read<double>('amount'), 23.45);
      expect(receipt.read<String>('cash_location_id'), drawerId);
      final journal = await db.customSelect(
        "SELECT id FROM journal_entries WHERE reference_type = 'receipt_voucher' AND reference_id = ? AND status = 'posted' AND deleted_at = ''",
        variables: <Variable<Object>>[
          Variable<String>(receipt.read<String>('id')),
        ],
      ).getSingle();
      final lines = await db.customSelect(
        'SELECT account_id, debit, credit FROM journal_lines WHERE entry_id = ?',
        variables: <Variable<Object>>[
          Variable<String>(journal.read<String>('id')),
        ],
      ).get();
      final cashAccount = await AccountingService.resolveAccountRole('cash');
      expect(lines, hasLength(2));
      final cashLine = lines.singleWhere(
        (line) => line.read<String>('account_id') == cashAccount,
      );
      expect(cashLine.read<double>('debit'), closeTo(23.45, 0.0001));
      expect(cashLine.read<double>('credit'), 0);
      final receivableLine = lines.singleWhere(
        (line) =>
            line.read<String>('account_id') == configuredReceivable.id,
      );
      expect(receivableLine.read<double>('debit'), 0);
      expect(receivableLine.read<double>('credit'), closeTo(23.45, 0.0001));
      expect(
        lines.fold<double>(0, (sum, line) => sum + line.read<double>('debit')),
        closeTo(23.45, 0.0001),
      );
      expect(
        lines.fold<double>(0, (sum, line) => sum + line.read<double>('credit')),
        closeTo(23.45, 0.0001),
      );
    },
  );
}
