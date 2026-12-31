import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_aging_service.dart';
import 'package:ventio/core/services/payment_voucher_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/models/payment_allocation.dart';
import 'package:ventio/models/product.dart';
import 'package:ventio/models/purchase_item.dart';
import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test('supplier aging reflects a purchase and allocated voucher from owner paths', () async {
    final store = await support.readyPhase5SqliteStore();
    await store.catalog.addOrUpdateProduct(support.phase5Product(
      id: 'm01w2-aging-product',
      code: 'M01W2-AGING-P',
      stock: 0,
      price: 20,
      cost: 12,
    ));
    final purchase = await store.commerce.createPurchase(
      supplierId: 'm01w2-aging-supplier',
      supplierName: 'M01 W2 aging supplier',
      receiveNow: true,
      paymentMethod: 'Credit',
      paymentStatus: 'credit',
      items: const <PurchaseItem>[
        PurchaseItem(
          productId: 'm01w2-aging-product',
          productName: 'M01 W2 aging product',
          quantity: 5,
          unitCost: 12,
        ),
      ],
    );
    final expectedPurchaseAmount = 5 * 12.0;
    final db = SqliteMigrationManager.database!;
    await PaymentVoucherService(db).createPayment(
      id: 'm01w2-aging-payment',
      voucherNo: 'M01W2-PV-1',
      supplierId: 'm01w2-aging-supplier',
      supplierName: 'M01 W2 aging supplier',
      amount: 20,
      paymentMethod: 'Bank',
      deviceId: store.runtime.identity.deviceId,
      branchId: store.runtime.identity.branchId,
      storeId: store.runtime.identity.storeId,
      idempotencyKey: 'm01w2-aging-payment-once',
      allocations: <PaymentAllocationDraft>[
        PaymentAllocationDraft(
          referenceId: purchase.id,
          amount: 20,
          referenceAmount: 20,
          referenceCurrency: 'USD',
        ),
      ],
    );

    final report = await AccountingAgingService.supplierAgingReport(
      asOfDate: DateTime.now().toUtc().add(const Duration(days: 2)),
    );
    expect(expectedPurchaseAmount, 60);
    expect(report.rows, hasLength(1));
    expect(report.rows.single.partyId, 'm01w2-aging-supplier');
    expect(report.total, 40);
    expect(report.openDocuments, hasLength(1));
    expect(report.openDocuments.single.id, purchase.id);
    expect(report.openDocuments.single.originalAmount, 60);
    expect(report.openDocuments.single.openAmount, 40);
  });
}
