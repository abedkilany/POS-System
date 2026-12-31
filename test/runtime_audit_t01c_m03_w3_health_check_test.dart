import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/app_logging_service.dart';
import 'package:ventio/features/maintenance/maintenance_page.dart';
import 'package:ventio/features/maintenance/maintenance_service.dart';
import 'package:ventio/features/maintenance/maintenance_models.dart';
import 'package:ventio/models/app_user.dart';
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

  test('M03 maintenance health calculates dangling price reference count',
      () async {
    final fixture = await M03Fixture.open();
    await fixture.store.catalog.addOrUpdateProduct(Product(
      id: 'm03-health-count-valid-product',
      name: 'M03 health count product',
      code: 'M03-HCOUNT',
      price: 12,
      cost: 8,
      stock: 0,
      category: 'Maintenance',
    ));
    await fixture.store.commerce.addOrUpdateSupplier(Supplier(
      id: 'm03-health-count-valid-supplier',
      name: 'M03 health count supplier',
      phone: '',
      address: '',
      notes: '',
    ));
    await fixture.store.commerce.addOrUpdateSupplierProductPrice(
      SupplierProductPrice(
        id: 'm03-health-count-two-dangling',
        productId: 'm03-health-count-absent-product',
        supplierId: 'm03-health-count-absent-supplier',
        cost: 5,
      ),
    );
    await fixture.store.commerce.addOrUpdateSupplierProductPrice(
      SupplierProductPrice(
        id: 'm03-health-count-one-dangling',
        productId: 'm03-health-count-valid-product',
        supplierId: 'm03-health-count-absent-supplier-2',
        cost: 7,
      ),
    );

    final summary = await MaintenanceService(fixture.store).runHealthCheck();
    final business = _businessCheck(summary);
    expect(business['level'], 'warning');
    expect(business['details'], {'problemCount': 3});
    expect(
      business['message'],
      contains('missing product m03-health-count-absent-product'),
    );
    expect(
      business['message'],
      contains('missing supplier m03-health-count-absent-supplier'),
    );
    expect(
      business['message'],
      contains('missing supplier m03-health-count-absent-supplier-2'),
    );
    final storedPrices = await fixture.database.customSelect(
      'SELECT COUNT(*) AS row_count FROM supplier_product_prices '
      "WHERE id IN ('m03-health-count-two-dangling', 'm03-health-count-one-dangling')",
    ).getSingle();
    expect(storedPrices.read<int>('row_count'), 2);
  });

  testWidgets(
    'M03 MaintenancePage recheck reports missing linked rows without changing SQLite',
    (tester) async {
      final directory =
          await Directory.systemTemp.createTemp('m03-health-ui-');
      addTearDown(() => directory.delete(recursive: true));
      final fixture = (await tester.runAsync(
        () => M03Fixture.open(
          file: File('${directory.path}/health.sqlite'),
        ),
      ))!;
      m03UseWideView(tester);
      await fixture.store.commerce.addOrUpdateSupplierProductPrice(
        SupplierProductPrice(
          id: 'm03-health-ui-invalid-price',
          productId: 'm03-health-ui-absent-product',
          supplierId: 'm03-health-ui-absent-supplier',
          cost: 9,
        ),
      );
      final before = await fixture.database.customSelect(
        "SELECT id, product_id, supplier_id, cost FROM supplier_product_prices "
        "WHERE id = 'm03-health-ui-invalid-price'",
      ).getSingle();

      await tester.pumpWidget(
        m03App(MaintenancePage(store: fixture.store)),
      );
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(tester.element(find.byType(MaintenancePage)));
      await tester.tap(
        find.widgetWithText(FilledButton, tr.text('quick_recheck')),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('m03-health-ui-absent-product'), findsOneWidget);
      expect(find.textContaining('m03-health-ui-absent-supplier'), findsOneWidget);
      final after = await fixture.database.customSelect(
        "SELECT id, product_id, supplier_id, cost FROM supplier_product_prices "
        "WHERE id = 'm03-health-ui-invalid-price'",
      ).getSingle();
      expect(after.data, before.data);
    },
  );

  testWidgets(
    'M03 restricted session cannot run maintenance Quick Recheck',
    (tester) async {
      m03UseWideView(tester);
      final fixture = await m03OpenWidgetFixture(tester);
      await fixture.store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm03-health-restricted-user',
          fullName: 'M03 restricted health session',
          username: 'm03-health-restricted-user',
          passwordHash: '',
          roleId: 'm03-health-restricted-role',
        ),
        currentRole: 'm03-health-restricted-role',
        permissions: const <String>{},
        rememberLogin: false,
      );

      await tester.pumpWidget(
        m03App(MaintenancePage(store: fixture.store)),
      );
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(
        tester.element(find.byType(MaintenancePage)),
      );
      final recheck = find.widgetWithText(
        FilledButton,
        tr.text('quick_recheck'),
      );
      expect(recheck, findsOneWidget);
      expect(tester.widget<FilledButton>(recheck).onPressed, isNull);
      await tester.tap(recheck);
      await tester.pumpAndSettle();
    },
  );
}
