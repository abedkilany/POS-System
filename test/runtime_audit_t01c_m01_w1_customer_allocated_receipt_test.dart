import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/customer.dart';
import 'package:ventio/models/payment_allocation.dart';
import 'package:ventio/models/sale_item.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  late AppStore store;

  setUp(() async {
    store = await support.readyPhase5SqliteStore();
  });

  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'allocated customer receipt applies the selected invoice balance',
    () async {
      const customerId = 'm01-w1-allocated-receipt-customer';
      const productId = 'm01-w1-allocated-receipt-product';
      await store.commerce.addOrUpdateCustomer(
        const Customer(
          id: customerId,
          name: 'M01 W1 Allocated Receipt Customer',
          phone: '',
          address: '',
        ),
      );
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: productId,
          code: 'M01-W1-ALLOCATED-RECEIPT',
          name: 'M01 W1 Allocated Receipt Product',
          stock: 0,
          price: 30,
          cost: 10,
        ),
      );
      final sale = await store.commerce.createSale(
        customerId: customerId,
        customerName: 'M01 W1 Allocated Receipt Customer',
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        items: const <SaleItem>[
          SaleItem(
            productId: productId,
            productName: 'M01 W1 Allocated Receipt Product',
            quantity: 2,
            unitPrice: 30,
          ),
        ],
      );
      expect(sale.invoiceTotal, 60);

      const paymentGrants = <String>{AppPermission.customersPaymentManage};
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm01-w1-allocated-receipt-actor',
          fullName: 'M01 W1 Allocated Receipt Actor',
          username: 'm01-w1-allocated-receipt-actor',
          roleId: 'm01-w1-allocated-receipt-role',
          passwordHash: '',
          extraPermissions: paymentGrants,
        ),
        currentRole: 'M01 W1 allocated receipt actor',
        permissions: paymentGrants,
        rememberLogin: false,
      );

      await store.accounting.settleAccountPayment(
        accountType: 'customer',
        accountId: customerId,
        accountName: 'M01 W1 Allocated Receipt Customer',
        amount: 24,
        paymentMethod: 'Card',
        idempotencyKey: 'm01-w1-allocated-receipt-key',
        allocations: <PaymentAllocationDraft>[
          PaymentAllocationDraft(
            referenceId: sale.id,
            referenceNumber: sale.invoiceNo,
            amount: 24,
            referenceAmount: 24,
            referenceCurrency: 'USD',
            exchangeRate: 1,
          ),
        ],
      );

      final db = SqliteMigrationManager.database!;
      final receipt = await db.customSelect(
        'SELECT id, customer_id, amount, unallocated_amount, status '
        'FROM receipt_vouchers WHERE idempotency_key = ?',
        variables: <Variable<Object>>[
          const Variable<String>('m01-w1-allocated-receipt-key'),
        ],
      ).getSingle();
      final allocation = await db.customSelect(
        'SELECT voucher_id, reference_id, amount, reference_amount, status '
        'FROM payment_allocations WHERE voucher_id = ? AND deleted_at = ? '
        'AND status = ?',
        variables: <Variable<Object>>[
          Variable<String>(receipt.read<String>('id')),
          const Variable<String>(''),
          const Variable<String>('active'),
        ],
      ).getSingle();
      final persistedSale = await db.customSelect(
        'SELECT customer_id, transaction_amount, paid_amount, '
        'payment_status FROM sales WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(sale.id)],
      ).getSingle();

      expect(receipt.read<String>('customer_id'), customerId);
      expect(receipt.read<double>('amount'), 24);
      expect(receipt.read<double>('unallocated_amount'), 0);
      expect(receipt.read<String>('status'), 'posted');
      expect(allocation.read<String>('voucher_id'), receipt.read<String>('id'));
      expect(allocation.read<String>('reference_id'), sale.id);
      expect(allocation.read<double>('amount'), 24);
      expect(allocation.read<double>('reference_amount'), 24);
      expect(allocation.read<String>('status'), 'active');
      expect(persistedSale.read<String>('customer_id'), customerId);
      expect(persistedSale.read<double>('transaction_amount'), 60);
      expect(persistedSale.read<double>('paid_amount'), 24);
      expect(persistedSale.read<String>('payment_status'), 'partial');
      expect(
        store.accounting.accountBalance('customer', customerId),
        36,
      );

      await store.accounting.settleAccountPayment(
        accountType: 'customer',
        accountId: customerId,
        accountName: 'M01 W1 Allocated Receipt Customer',
        amount: 24,
        paymentMethod: 'Card',
        idempotencyKey: 'm01-w1-allocated-receipt-key',
        allocations: <PaymentAllocationDraft>[
          PaymentAllocationDraft(
            referenceId: sale.id,
            referenceNumber: sale.invoiceNo,
            amount: 24,
            referenceAmount: 24,
            referenceCurrency: 'USD',
            exchangeRate: 1,
          ),
        ],
      );
      final receiptCount = await db.customSelect(
        'SELECT COUNT(*) AS row_count FROM receipt_vouchers '
        'WHERE idempotency_key = ?',
        variables: <Variable<Object>>[
          const Variable<String>('m01-w1-allocated-receipt-key'),
        ],
      ).getSingle();
      final allocationCount = await db.customSelect(
        'SELECT COUNT(*) AS row_count FROM payment_allocations '
        'WHERE voucher_id = ? AND deleted_at = ? AND status = ?',
        variables: <Variable<Object>>[
          Variable<String>(receipt.read<String>('id')),
          const Variable<String>(''),
          const Variable<String>('active'),
        ],
      ).getSingle();
      final saleAfterReplay = await db.customSelect(
        'SELECT paid_amount FROM sales WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(sale.id)],
      ).getSingle();
      expect(receiptCount.read<int>('row_count'), 1);
      expect(allocationCount.read<int>('row_count'), 1);
      expect(saleAfterReplay.read<double>('paid_amount'), 24);
    },
  );
}
