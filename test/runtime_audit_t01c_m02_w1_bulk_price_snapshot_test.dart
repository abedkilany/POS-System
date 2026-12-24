import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/snapshot/unified_snapshot.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test('M02-W1 bulk price adjustment reaches pricing snapshot with history', () async {
    final store = await support.readyPhase5SqliteStore();
    const permissions = {AppPermission.productsCreate, AppPermission.productsEdit};
    await store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'm02-w1-bulk-price-editor',
        fullName: 'Bulk price editor',
        username: 'm02-w1-bulk-price-editor',
        passwordHash: '',
        roleId: 'm02-w1-bulk-price-editor',
        extraPermissions: permissions,
      ),
      currentRole: 'Bulk price editor',
      permissions: permissions,
      rememberLogin: false,
    );
    final product = support.phase5Product(
      id: 'm02-w1-bulk-priced-product',
      code: 'M02-W1-BULK-PRICE',
      name: 'Bulk priced item',
      stock: 0,
      price: 10,
    );
    await store.catalog.addOrUpdateProduct(product);
    await store.catalog.setProductBasePriceForList(
      productId: product.id,
      priceListId: 'retail',
      amount: 10,
      currencyCode: 'USD',
    );
    final adjusted = await store.catalog.bulkAdjustProductPrices(
      productIds: [product.id],
      priceListId: 'retail',
      percentage: 20,
      increase: true,
    );
    expect(adjusted.updatedCount, 1);
    final currentPrice = store.catalog.productPriceFor(product.id, 'retail')!;
    expect(currentPrice.baseAmount, 12);
    final currentHistory = (await store.catalog.productPriceHistoryForProduct(product.id))
        .singleWhere((entry) => entry.batchId == adjusted.batchId);
    expect(currentHistory.oldAmount, 10);
    expect(currentHistory.newAmount, 12);
    expect(currentHistory.changeType, 'increase');

    final chunks = await store.sync.exportSnapshotChunks(
      sectionIds: {UnifiedSnapshotCatalog.productsCustomersSuppliers.id},
    );
    final payload = store.sync.snapshotPayloadFromChunks(chunks);
    final prices = (payload['productPrices'] as List<dynamic>)
        .cast<Map<String, dynamic>>();
    final priceRow = prices.singleWhere((row) =>
        row['productId'] == product.id && row['priceListId'] == 'retail');
    expect(priceRow['baseAmount'], 12);
    expect(priceRow['baseCurrencyCode'], 'USD');
    final histories = (payload['productPriceHistory'] as List<dynamic>)
        .cast<Map<String, dynamic>>();
    final historyRow = histories.singleWhere((row) =>
        row['productId'] == product.id && row['batchId'] == adjusted.batchId);
    expect(historyRow['oldAmount'], 10);
    expect(historyRow['newAmount'], 12);
    expect(historyRow['changeType'], 'increase');
  });
}
