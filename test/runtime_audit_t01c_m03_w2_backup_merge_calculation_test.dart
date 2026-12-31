import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/features/assistant/assistant_read_tool_service.dart';
import 'package:ventio/models/app_identity.dart';
import 'package:ventio/models/product.dart';
import 'package:ventio/models/sale_item.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

String _date(DateTime value) =>
    '${value.year.toString().padLeft(4, '0')}-'
    '${value.month.toString().padLeft(2, '0')}-'
    value.day.toString().padLeft(2, '0');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('SYS-003 merged Host backup preserves sales summary calculation',
      () async {
    var host = await M03Fixture.open(
      role: DeviceRole.host,
      syncMode: SyncMode.lanOnly,
    );
    addTearDown(() => host.close());
    const productId = 'm03-backup-calculation-product';
    await host.store.catalog.addOrUpdateProduct(
      Product(
        id: productId,
        name: 'M03 backup calculation product',
        code: 'M03-BACKUP-CALC',
        price: 13,
        cost: 6,
        stock: 5,
        category: 'M03',
      ),
    );
    await host.store.commerce.createSale(
      customerName: 'M03 backup calculation customer',
      paymentMethod: 'Cash',
      paymentStatus: 'paid',
      items: const <SaleItem>[
        SaleItem(
          productId: productId,
          productName: 'M03 backup calculation product',
          quantity: 3,
          unitPrice: 13,
        ),
      ],
    );
    final today = _date(DateTime.now());
    final backup = await host.store.recovery.exportBackupJson();
    await host.close();

    final fixture = await M03Fixture.open(
      role: DeviceRole.client,
      syncMode: SyncMode.directConnected,
    );
    addTearDown(fixture.close);
    await fixture.store.recovery.mergeBackupJson(backup);

    final report = await AssistantReadToolService.execute(
      store: fixture.store,
      name: 'sales_summary',
      arguments: <String, Object?>{'from': today, 'to': today},
    );
    final data = Map<String, Object?>.from(report['data'] as Map);
    final currencyRows = (data['grossBaseAmountsByCurrency'] as List)
        .cast<Map<String, Object?>>();
    expect(data['invoiceCount'], 1);
    expect(currencyRows, hasLength(1));
    expect(currencyRows.single['currency'], 'USD');
    expect(currencyRows.single['grossAmount'], 39);
  });
}
