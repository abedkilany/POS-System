import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/sale_item.dart';
import 'package:ventio/models/store_profile.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test('M02-W1 store currency setting drives sale currency consumer', () async {
    final store = await support.readyPhase5SqliteStore();
    const permissions = {AppPermission.settingsManage, AppPermission.salesCreate};
    await store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'm02-w1-currency-settings-manager',
        fullName: 'Currency settings manager',
        username: 'm02-w1-currency-settings-manager',
        passwordHash: '',
        roleId: 'm02-w1-currency-settings-manager',
        extraPermissions: permissions,
      ),
      currentRole: 'Currency settings manager',
      permissions: permissions,
      rememberLogin: false,
    );

    await store.runtime.updateStoreProfile(store.runtime.profile.copyWith(
      currency: 'LBP',
      baseCurrency: 'LBP',
      currencies: const [
        FinancialCurrency(
          code: 'USD', name: 'US Dollar', symbol: r'$',
          decimalPlaces: 2, cashDecimalPlaces: 2),
        FinancialCurrency(
          code: 'LBP', name: 'Lebanese Pound', symbol: 'LBP',
          decimalPlaces: 0, cashDecimalPlaces: 0, isBase: true),
      ],
      exchangeRates: const [
        CurrencyExchangeRate(
          id: 'm02-w1-cross-module-usd-lbp',
          fromCurrency: 'USD', toCurrency: 'LBP', rate: 89500,
          effectiveAt: DateTime.utc(2020), source: 'audit fixture'),
      ],
      usdToLbpRate: 89500,
    ));
    await store.catalog.addOrUpdateProduct(support.phase5Product(
      id: 'm02-w1-cross-module-product',
      code: 'M02-W1-XMODULE-CURRENCY',
      stock: 2,
      price: 89500,
      cost: 0,
    ));

    final sale = await store.commerce.createSale(
      customerId: 'm02-w1-cross-module-customer',
      customerName: 'Currency consumer',
      paymentMethod: 'Credit',
      paymentStatus: 'credit',
      invoiceCurrency: 'USD',
      paymentCurrency: 'USD',
      items: const [
        SaleItem(
          productId: 'm02-w1-cross-module-product',
          productName: 'Currency consumer product',
          quantity: 1,
          unitPrice: 89500,
        ),
      ],
    );

    expect(sale.baseCurrency, 'LBP');
    expect(sale.invoiceCurrency, 'USD');
    expect(sale.exchangeRateAtInvoice, closeTo(1 / 89500, 1e-10));
    expect(sale.transactionAmount, closeTo(1, 1e-8));
    expect(sale.baseAmount, closeTo(89500, 1e-8));

    final db = SqliteMigrationManager.database!;
    final durable = await db.customSelect(
      'SELECT invoice_currency, base_currency, transaction_amount, base_amount '
      'FROM sales WHERE id = ?',
      variables: [Variable<String>(sale.id)],
    ).getSingle();
    expect(durable.read<String>('invoice_currency'), 'USD');
    expect(durable.read<String>('base_currency'), 'LBP');
    expect(durable.read<double>('transaction_amount'), closeTo(1, 1e-8));
    expect(durable.read<double>('base_amount'), closeTo(89500, 1e-8));
  });
}
