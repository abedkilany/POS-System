import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/models/purchase_item.dart';
import 'package:ventio/models/sensitive_action.dart';
import 'package:ventio/models/user_role.dart';
import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test('purchase return owner path derives refundable cash from returned quantity', () async {
    final store = await support.readyPhase5SqliteStore();
    await store.catalog.addOrUpdateProduct(support.phase5Product(
      id: 'm01w2-refund-product',
      code: 'M01W2-REFUND-P',
      stock: 0,
      price: 10,
      cost: 6,
    ));
    final purchase = await store.commerce.createPurchase(
      supplierId: 'm01w2-refund-supplier',
      supplierName: 'M01 W2 refund supplier',
      items: const <PurchaseItem>[
        PurchaseItem(
          productId: 'm01w2-refund-product',
          productName: 'M01 W2 refund product',
          quantity: 2,
          unitCost: 6,
        ),
      ],
      receiveNow: true,
      paymentStatus: 'credit',
      paymentMethod: 'Credit',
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
      items: <PurchaseItem>[
        PurchaseItem(
          sourceLineId: purchase.items.single.lineId,
          productId: 'm01w2-refund-product',
          productName: 'M01 W2 refund product',
          quantity: 1,
          unitCost: 6,
        ),
      ],
      reason: 'M01 W2 refund calculation fixture',
    );

    // One returned unit at the purchase unit cost gives a 6 cash entitlement.
    expect(await store.commerce.refundablePurchaseReturnCashAmount(returned.id),
        6);
  });
}
