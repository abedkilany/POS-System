import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/payment_voucher_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/payment_allocation.dart';
import 'package:ventio/models/payment_voucher.dart';
import 'package:ventio/models/purchase.dart';
import 'package:ventio/models/purchase_item.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Future<AppStore> _seedStore() async {
  final store = await support.readyPhase5SqliteStore();
  await store.catalog.addOrUpdateProduct(support.phase5Product(
    id: 'audit-purchase-currency-product',
    code: 'AUD-PUR-CURRENCY',
    stock: 0,
    price: 10,
    cost: 4,
  ));
  return store;
}

Future<Purchase> _createCreditPurchase(AppStore store) =>
    store.commerce.createPurchase(
      supplierId: 'audit-s',
      supplierName: 'Audit supplier',
      receiveNow: true,
      paymentMethod: 'Credit',
      paymentStatus: 'credit',
      items: const <PurchaseItem>[
        PurchaseItem(
          productId: 'audit-purchase-currency-product',
          productName: 'Currency audit product',
          quantity: 10,
          unitCost: 4,
        ),
      ],
    );

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'zero-paid credit purchase keeps credit status when allocation cache rebuilds (R08)',
    () async {
      final store = await _seedStore();
      final purchase = await _createCreditPurchase(store);
      final db = SqliteMigrationManager.database!;

      Future<String> persistedStatus() async {
        final row = await db.customSelect(
          'SELECT payment_status FROM purchases WHERE id = ?',
          variables: <Variable<Object>>[Variable<String>(purchase.id)],
        ).getSingle();
        return row.read<String>('payment_status');
      }

      expect(await persistedStatus(), 'credit');
      expect(
        await PaymentVoucherService(db)
            .syncPurchasePaymentCacheFromAllocations(
          purchaseId: purchase.id,
          deviceId: store.runtime.identity.deviceId,
        ),
        0,
      );
      expect(await persistedStatus(), 'credit');
    },
  );

  test(
    'non-base supplier payment is rejected or keeps its USD reference allocation (R07)',
    () async {
      final store = await _seedStore();
      final purchase = await _createCreditPurchase(store);
      final db = SqliteMigrationManager.database!;
      PaymentVoucher? payment;
      try {
        payment = await PaymentVoucherService(db).createPayment(
          id: 'audit-r07-lbp-payment',
          supplierId: 'audit-s',
          supplierName: 'Audit supplier',
          amount: 3600000,
          currency: 'LBP',
          paymentMethod: 'Credit',
          allocations: <PaymentAllocationDraft>[
            PaymentAllocationDraft(
              referenceId: purchase.id,
              amount: 3600000,
              referenceAmount: 40,
              referenceCurrency: 'USD',
              exchangeRate: 90000,
            ),
          ],
          deviceId: store.runtime.identity.deviceId,
          branchId: store.runtime.identity.branchId,
          storeId: store.runtime.identity.storeId,
          idempotencyKey: 'audit-r07-non-base-currency',
        );
      } catch (_) {
        // Safe rejection is valid only if the transaction leaves no durable
        // voucher or allocation.
      }

      final vouchers = await db.customSelect(
        "SELECT id FROM payment_vouchers WHERE id = 'audit-r07-lbp-payment'",
      ).get();
      final allocations = await db.customSelect(
        "SELECT reference_amount AS referenceAmount, reference_currency AS referenceCurrency, exchange_rate AS exchangeRate FROM payment_allocations WHERE voucher_id = 'audit-r07-lbp-payment' AND deleted_at = ''",
      ).get();
      if (payment == null) {
        expect(vouchers, isEmpty);
        expect(allocations, isEmpty);
      } else {
        expect(vouchers, hasLength(1));
        expect(allocations, hasLength(1));
        expect(allocations.single.data['referenceAmount'], 40);
        expect(allocations.single.data['referenceCurrency'], 'USD');
        expect(allocations.single.data['exchangeRate'], 90000);
      }
    },
  );
}
