import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/local_database_service.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  test(
    'selected product restore leaves unselected identity byte-stable',
    () async {
      final store = await support.readyPhase5SqliteStore();
      addTearDown(support.shutdownPhase5SqliteStoreForTesting);

      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: 'r12-a05-sys002-identity-product',
          code: 'R12-A05-SYS002',
          name: 'Current product',
        ),
      );
      final backup = jsonDecode(await store.recovery.exportBackupJson())
          as Map<String, dynamic>;
      final products = backup['products'] as List<dynamic>;
      final product = Map<String, dynamic>.from(
        products.singleWhere((item) =>
            (item as Map<String, dynamic>)['id'] ==
            'r12-a05-sys002-identity-product') as Map,
      );
      product['name'] = 'Restored product';
      final productIndex = products.indexWhere((item) =>
          (item as Map<String, dynamic>)['id'] ==
          'r12-a05-sys002-identity-product');
      products[productIndex] = product;

      final identityBefore = Map<String, dynamic>.from(
        store.runtime.identity.toJson(),
      );
      final persistedIdentityBefore =
          LocalDatabaseService.getString('app_identity_v1');

      await store.recovery.importBackupJson(
        jsonEncode(backup),
        selectedSectionIds: <String>{'products'},
      );

      expect(store.runtime.identity.toJson(), identityBefore);
      expect(
        LocalDatabaseService.getString('app_identity_v1'),
        persistedIdentityBefore,
      );
      expect(
        store.catalog.products
            .singleWhere((item) =>
                item.id == 'r12-a05-sys002-identity-product')
            .name,
        'Restored product',
      );
    },
  );
}
