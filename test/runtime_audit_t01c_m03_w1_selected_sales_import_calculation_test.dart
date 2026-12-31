import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/models/customer.dart';
import 'package:ventio/models/product.dart';
import 'package:ventio/models/sale_item.dart';
import 'package:ventio/models/sensitive_action.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('selected sales import preserves calculated invoice totals', () async {
    var source = await M03Fixture.open();
    await source.store.catalog.addOrUpdateProduct(
      Product(
        id: 'm03-w1-sales-import-product',
        code: 'M03-SALES-IMPORT',
        name: 'Imported sale item',
        price: 12,
        cost: 5,
        stock: 10,
        category: 'M03 sales import',
      ),
    );
    final sale = await source.store.commerce.createSale(
      customerId: 'm03-w1-sales-import-customer',
      customerName: 'M03 import customer',
      paymentMethod: 'Cash',
      paymentStatus: 'paid',
      items: const <SaleItem>[
        SaleItem(
          productId: 'm03-w1-sales-import-product',
          productName: 'Imported sale item',
          quantity: 3,
          unitPrice: 12,
          unitCost: 5,
        ),
      ],
    );
    final backup = await source.store.recovery.exportBackupJson();
    await source.close();

    final target = await M03Fixture.open();
    addTearDown(target.close);
    await target.store.catalog.addOrUpdateProduct(
      Product(
        id: 'm03-w1-sales-import-product',
        code: 'M03-SALES-IMPORT',
        name: 'Imported sale item',
        price: 12,
        cost: 5,
        stock: 10,
        category: 'M03 sales import',
      ),
    );
    await target.store.commerce.addOrUpdateCustomer(
      const Customer(
        id: 'm03-w1-sales-import-customer',
        name: 'M03 import customer',
        phone: '',
        address: '',
      ),
    );
    expect(
      await target.store.security.authorizeSensitiveAction(
        action: SensitiveAction.backupRestore,
        password: M03Fixture.ownerPassword,
      ),
      isTrue,
    );
    await target.store.recovery.importBackupJson(
      backup,
      selectedSectionIds: const <String>{'sales'},
    );

    final imported = target.store.commerce.sales.singleWhere(
      (candidate) => candidate.id == sale.id,
    );
    expect(imported.items.single.lineTotal, 36);
    expect(imported.subtotal, 36);
    expect(imported.total, 36);
    expect(imported.invoiceTotal, 36);
  });
}
