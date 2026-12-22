import 'package:flutter_test/flutter_test.dart';
import 'package:drift/drift.dart' hide isNotNull;
import 'package:ventio/core/shortcuts/app_shortcuts.dart';
import 'package:ventio/core/services/barcode_feedback_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/sale_item.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Future<double> _openDeficit(String productId) async {
  final row = await SqliteMigrationManager.database!.customSelect(
    "SELECT COALESCE(SUM(quantity_open), 0) AS n FROM inventory_stock_deficits WHERE product_id = ? AND status = 'open'",
    variables: <Variable<Object>>[Variable<String>(productId)],
  ).getSingle();
  return (row.data['n'] as num).toDouble();
}

void main() {
  late AppStore store;

  setUp(() async {
    store = await support.readyPhase5SqliteStore();
  });

  tearDown(() async {
    await support.shutdownPhase5SqliteStoreForTesting();
  });

  test('AUD-T01C-W15-001 device identity normalizes, persists, and sync-records once', () async {
    await store.sync.ensureLoaded();
    final before = store.sync.changes.where((c) => c.entityType == 'app_identity').length;
    await store.runtime.updateDeviceName('  Front   Cash   Register  ');
    expect(store.runtime.identity.deviceName, 'Front Cash Register');
    expect(store.sync.changes.where((c) => c.entityType == 'app_identity'), hasLength(before + 1));
    expect(store.sync.changes.lastWhere((c) => c.entityType == 'app_identity').payload['deviceName'], 'Front Cash Register');
    await store.runtime.updateDeviceName('Front Cash Register');
    expect(store.sync.changes.where((c) => c.entityType == 'app_identity'), hasLength(before + 1));
    await store.runtime.reloadAllAfterDatabaseChange();
    expect(store.runtime.identity.deviceName, 'Front Cash Register');
    await expectLater(store.runtime.updateDeviceName('  '), throwsA(isA<ArgumentError>()));
    await expectLater(store.runtime.updateDeviceName('x' * 61), throwsA(isA<ArgumentError>()));
    expect(store.runtime.identity.deviceName, 'Front Cash Register');
  });

  test('AUD-T01C-W15-002 settings permission denies device name and profile writes', () async {
    final user = store.security.activeUser!;
    await store.security.applySessionUser(activeUser: user, currentRole: 'Cashier', permissions: <String>{}, rememberLogin: true);
    final oldName = store.runtime.identity.deviceName;
    final oldProfile = store.runtime.profile;
    await expectLater(store.runtime.updateDeviceName('Denied device'), throwsA(anything));
    await expectLater(store.runtime.updateStoreProfile(oldProfile.copyWith(allowNegativeStock: !oldProfile.allowNegativeStock)), throwsA(anything));
    expect(store.runtime.identity.deviceName, oldName);
    expect(store.runtime.profile.allowNegativeStock, oldProfile.allowNegativeStock);
  });

  test('AUD-T01C-W15-003 negative stock policy controls sale admission and deficit accounting', () async {
    await store.catalog.addOrUpdateProduct(support.phase5Product(id: 'w15-policy', code: 'W15-POL', stock: 0, price: 10, cost: 4));
    await store.runtime.updateStoreProfile(store.runtime.profile.copyWith(allowNegativeStock: false));
    final beforeSales = store.commerce.sales.length;
    await expectLater(store.commerce.createSale(customerId: 'w15-c', customerName: 'Customer', paymentMethod: 'Credit', paymentStatus: 'credit', items: const [SaleItem(productId: 'w15-policy', productName: 'Policy item', quantity: 1, unitPrice: 10)]), throwsA(anything));
    expect(store.commerce.sales, hasLength(beforeSales));
    expect(await store.inventory.totalStockFromSqlite('w15-policy'), 0);

    await store.runtime.updateStoreProfile(store.runtime.profile.copyWith(allowNegativeStock: true));
    await store.commerce.createSale(customerId: 'w15-c', customerName: 'Customer', paymentMethod: 'Credit', paymentStatus: 'credit', items: const [SaleItem(productId: 'w15-policy', productName: 'Policy item', quantity: 1, unitPrice: 10)]);
    expect(store.commerce.sales, hasLength(beforeSales + 1));
    expect(await _openDeficit('w15-policy'), 1);
  });

  test('AUD-T01C-W15-004 policy changes govern later operations and survive reload', () async {
    await store.catalog.addOrUpdateProduct(support.phase5Product(id: 'w15-policy-reload', code: 'W15-R', stock: 0, price: 10, cost: 4));
    await store.runtime.updateStoreProfile(store.runtime.profile.copyWith(allowNegativeStock: true));
    await store.runtime.reloadAllAfterDatabaseChange();
    expect(store.runtime.profile.allowNegativeStock, isTrue);
    await store.commerce.createSale(customerId: 'w15-c', customerName: 'Customer', paymentMethod: 'Credit', paymentStatus: 'credit', items: const [SaleItem(productId: 'w15-policy-reload', productName: 'Policy item', quantity: 2, unitPrice: 10)]);
    expect(await _openDeficit('w15-policy-reload'), 2);
    await store.runtime.updateStoreProfile(store.runtime.profile.copyWith(allowNegativeStock: false));
    await expectLater(store.commerce.createSale(customerId: 'w15-c', customerName: 'Customer', paymentMethod: 'Credit', paymentStatus: 'credit', items: const [SaleItem(productId: 'w15-policy-reload', productName: 'Policy item', quantity: 1, unitPrice: 10)]), throwsA(anything));
    expect(await _openDeficit('w15-policy-reload'), 2);
  });

  test('AUD-T01C-W15-005 retries and concurrent policy edits leave one persisted final setting', () async {
    final profile = store.runtime.profile;
    await store.runtime.updateStoreProfile(profile.copyWith(allowNegativeStock: true));
    final changeCount = store.sync.changes.where((c) => c.entityType == 'store_profile').length;
    await store.runtime.updateStoreProfile(store.runtime.profile.copyWith(allowNegativeStock: true));
    expect(store.sync.changes.where((c) => c.entityType == 'store_profile'), hasLength(changeCount + 1));
    await Future.wait([
      store.runtime.updateStoreProfile(store.runtime.profile.copyWith(allowNegativeStock: false)),
      store.runtime.updateStoreProfile(store.runtime.profile.copyWith(allowNegativeStock: true)),
    ]);
    final persisted = store.runtime.profile.allowNegativeStock;
    await store.runtime.reloadAllAfterDatabaseChange();
    expect(store.runtime.profile.allowNegativeStock, persisted);
    expect(store.sync.changes.where((c) => c.entityType == 'store_profile').length, greaterThan(changeCount + 1));
  });

  test('AUD-T01C-W15-006 shortcut and barcode preferences retain independent bounded values', () async {
    final defaults = SaleShortcutSettings.defaults();
    final updated = defaults.copyWithSaleActionKey(SaleShortcutAction.searchProduct, 'F6');
    await updated.save();
    expect(SaleShortcutSettings.load().keyForSaleAction(SaleShortcutAction.searchProduct), 'F6');
    await SaleShortcutSettings.defaults().save();
    expect(SaleShortcutSettings.load().keyForSaleAction(SaleShortcutAction.searchProduct), 'F2');

    final bounded = BarcodeFeedbackSettings.defaults.copyWith(volume: 1.5);
    expect(bounded.volume, 1);
    const configured = BarcodeFeedbackSettings(soundEnabled: false, vibrationEnabled: true, volume: 0.37);
    await BarcodeFeedbackService.saveSettings(configured);
    expect(BarcodeFeedbackService.loadSettings().soundEnabled, isFalse);
    expect(BarcodeFeedbackService.loadSettings().vibrationEnabled, isTrue);
    expect(BarcodeFeedbackService.loadSettings().volume, 0.37);
  });
}
