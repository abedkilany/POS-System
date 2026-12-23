import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/app_logging_service.dart';
import 'package:ventio/features/maintenance/maintenance_service.dart';
import 'package:ventio/features/maintenance/maintenance_models.dart';
import 'package:ventio/models/product.dart';
import 'package:ventio/models/supplier.dart';
import 'package:ventio/models/supplier_product_price.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

Future<int> _count(M03Fixture fixture, String table) async =>
    (await fixture.database.customSelect(
      'SELECT COUNT(*) AS row_count FROM $table',
    ).getSingle()).read<int>('row_count');

Map<String, dynamic> _businessCheck(MaintenanceSummary summary) {
  final report = summary.databaseDetails['phase10ProductionHealth']
      as Map<String, dynamic>;
  return (report['checks'] as List<dynamic>)
      .cast<Map<String, dynamic>>()
      .singleWhere((check) => check['id'] == 'phase10_business_data');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'M03 maintenance health check reports cross-module checks without changing stored rows',
    () async {
      final fixture = await M03Fixture.open();
      await fixture.store.catalog.addOrUpdateProduct(Product(
        id: 'm03-health-product',
        name: 'M03 health check product',
        code: 'M03-HEALTH',
        price: 11,
        cost: 7,
        stock: 0,
        category: 'Maintenance',
      ));
      await fixture.store.commerce.addOrUpdateSupplier(Supplier(
        id: 'm03-health-supplier',
        name: 'M03 health check supplier',
        phone: '',
        address: '',
        notes: '',
      ));
      await fixture.store.commerce.addOrUpdateSupplierProductPrice(
        SupplierProductPrice(
          id: 'm03-health-price',
          productId: 'm03-health-product',
          supplierId: 'm03-health-supplier',
          cost: 7,
        ),
      );
      await AuditLogger.flushPending();
      final before = <String, int>{
        for (final table in [
          'products',
          'suppliers',
          'supplier_product_prices',
          'sales',
          'purchases',
          'stock_movements',
          'account_transactions',
          'audit_logs',
        ])
          table: await _count(fixture, table),
      };

      final summary = await MaintenanceService(fixture.store).runHealthCheck(
        deep: false,
      );
      final production =
          summary.databaseDetails['phase10ProductionHealth'] as Map<String, dynamic>;
      final checks = (production['checks'] as List<dynamic>)
          .cast<Map<String, dynamic>>();
      final checkIds = checks.map((check) => check['id']).toSet();
      expect(checkIds, containsAll([
        'phase10_sqlite_integrity',
        'phase10_audit_chain',
        'phase10_business_data',
        'phase10_inventory_traceability',
        'phase10_accounting_integrity',
      ]));
      final business = _businessCheck(summary);
      expect(business['level'], 'healthy');
      expect(business['details'], {'problemCount': 0});
      expect(summary.counts['products'], before['products']);
      expect(summary.counts['suppliers'], before['suppliers']);
      final price = await fixture.database.customSelect(
        "SELECT product_id, supplier_id, cost FROM supplier_product_prices "
        "WHERE id = 'm03-health-price'",
      ).getSingle();
      expect(price.data, {
        'product_id': 'm03-health-product',
        'supplier_id': 'm03-health-supplier',
        'cost': 7,
      });

      final after = <String, int>{
        for (final table in before.keys) table: await _count(fixture, table),
      };
      expect(after, before);
    },
  );

  test('maintenance business integrity identifies both absent price references',
      () async {
    final fixture = await M03Fixture.open();
    await fixture.store.commerce.addOrUpdateSupplierProductPrice(
      SupplierProductPrice(
        id: 'm03-unmatched-price-references',
        productId: 'm03-absent-product',
        supplierId: 'm03-absent-supplier',
        cost: 5,
      ),
    );

    final summary = await MaintenanceService(fixture.store).runHealthCheck();
    final business = _businessCheck(summary);
    expect(business['level'], 'warning');
    expect(business['details'], {'problemCount': 2});
    expect(business['message'], contains('missing product m03-absent-product'));
    expect(business['message'], contains('missing supplier m03-absent-supplier'));

    final price = await fixture.database.customSelect(
      "SELECT product_id, supplier_id FROM supplier_product_prices "
      "WHERE id = 'm03-unmatched-price-references'",
    ).getSingle();
    expect(price.data, {
      'product_id': 'm03-absent-product',
      'supplier_id': 'm03-absent-supplier',
    });
  });
}
