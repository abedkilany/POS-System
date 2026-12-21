import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/payment_voucher_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/models/payment_allocation.dart';
import 'package:ventio/models/sale_item.dart';
import 'package:ventio/models/store_profile.dart';

import 'app_store_workflow_test.dart' as cashFixture;
import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'USD cash receipt settles an LBP invoice without currency drift (R52)',
    () async {
      final store = await support.readyPhase5SqliteStore();
      final currentProfile = store.runtime.profile;
      await store.runtime.updateStoreProfile(
        currentProfile.copyWith(
          currency: 'USD',
          baseCurrency: 'USD',
          currencies: const <FinancialCurrency>[
            FinancialCurrency(
              code: 'USD',
              name: 'US Dollar',
              symbol: r'$',
              decimalPlaces: 2,
              cashDecimalPlaces: 2,
            ),
            FinancialCurrency(
              code: 'LBP',
              name: 'Lebanese Pound',
              symbol: 'LBP',
              decimalPlaces: 0,
              cashDecimalPlaces: 0,
            ),
          ],
          exchangeRates: <CurrencyExchangeRate>[
            CurrencyExchangeRate(
              id: 'audit-r52-usd-lbp-rate',
              fromCurrency: 'USD',
              toCurrency: 'LBP',
              rate: 90000,
              effectiveAt: DateTime.utc(2020),
              source: 'audit fixture',
            ),
          ],
          usdToLbpRate: 90000,
          defaultSaleInvoiceCurrency: 'LBP',
          defaultSalePaymentCurrency: 'USD',
        ),
      );
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: 'audit-r52-currency-product',
          code: 'AUD-R52-CURRENCY',
          stock: 0,
          price: 10,
          cost: 4,
        ),
      );
      final sale = await store.commerce.createSale(
        customerId: 'audit-r52-customer',
        customerName: 'Currency audit customer',
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        invoiceCurrency: 'LBP',
        paymentCurrency: 'USD',
        items: const <SaleItem>[
          SaleItem(
            productId: 'audit-r52-currency-product',
            productName: 'Currency audit product',
            quantity: 1,
            unitPrice: 10,
          ),
        ],
      );
      final drawerId = await cashFixture.seedOpenCashDrawerForStore(store);
      final drawerSessionId =
          'shift-${store.runtime.identity.storeId.toLowerCase()}';
      final db = SqliteMigrationManager.database!;
      await PaymentVoucherService(db).createReceipt(
        id: 'audit-r52-usd-receipt',
        customerId: 'audit-r52-customer',
        customerName: 'Currency audit customer',
        amount: 10,
        currency: 'USD',
        paymentMethod: 'Cash',
        cashLocationId: drawerId,
        cashDrawerSessionId: drawerSessionId,
        allocations: <PaymentAllocationDraft>[
          PaymentAllocationDraft(
            referenceId: sale.id,
            amount: 10,
            referenceAmount: 900000,
            referenceCurrency: 'LBP',
            exchangeRate: 90000,
          ),
        ],
        deviceId: store.runtime.identity.deviceId,
        branchId: store.runtime.identity.branchId,
        storeId: store.runtime.identity.storeId,
        idempotencyKey: 'audit-r52-usd-receipt-key',
      );

      final invoice = await db.customSelect(
        'SELECT transaction_amount AS transactionAmount, paid_amount AS paidAmount, payment_status AS paymentStatus, invoice_currency AS invoiceCurrency FROM sales WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(sale.id)],
      ).getSingle();
      final allocation = await db.customSelect(
        'SELECT amount, currency, reference_amount AS referenceAmount, reference_currency AS referenceCurrency, exchange_rate AS exchangeRate FROM payment_allocations WHERE voucher_id = ? AND deleted_at = \'\' AND status = \'active\'',
        variables: <Variable<Object>>[
          const Variable<String>('audit-r52-usd-receipt'),
        ],
      ).getSingle();
      final cash = await db.customSelect(
        "SELECT amount, currency FROM cash_ledger_transactions WHERE reference_id = 'audit-r52-usd-receipt' AND deleted_at = ''",
      ).getSingle();

      expect(invoice.data['transactionAmount'], 900000);
      expect(invoice.data['paidAmount'], 900000);
      expect(invoice.data['paymentStatus'], 'paid');
      expect(invoice.data['invoiceCurrency'], 'LBP');
      expect(allocation.data['amount'], 10);
      expect(allocation.data['currency'], 'USD');
      expect(allocation.data['referenceAmount'], 900000);
      expect(allocation.data['referenceCurrency'], 'LBP');
      expect(allocation.data['exchangeRate'], 90000);
      expect(cash.data['amount'], 10);
      expect(cash.data['currency'], 'USD');
      await store.accounting.refreshFromSqlite();
      expect(store.accounting.accountBalance('customer', 'audit-r52-customer'), 0);
    },
  );
}
