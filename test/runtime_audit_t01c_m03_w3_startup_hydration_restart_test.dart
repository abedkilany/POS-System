import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/features/products/products_page.dart';
import 'package:ventio/models/product.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  testWidgets(
    'M03 fresh AppStore startup hydrates a persisted product after SQLite reopen',
    (tester) async {
      final root = Directory.systemTemp.createTempSync('m03-startup-hydration-');
      addTearDown(() => root.deleteSync(recursive: true));
      final databaseFile = File('${root.path}/store.sqlite');
      final secureValues = <String, String>{};
      var fixture = (await tester.runAsync(
        () => M03Fixture.open(
          file: databaseFile,
          secureStorageValues: secureValues,
        ),
      ))!;
      const productId = 'm03-startup-hydration-product';
      await fixture.store.addOrUpdateProduct(
        Product(
          id: productId,
          name: 'M03 startup persisted product',
          code: 'M03-STARTUP-001',
          price: 4.75,
          cost: 2.25,
          stock: 0,
          category: 'M03 startup fixture',
        ),
      );
      final storedBeforeClose = await fixture.database.customSelect(
        'SELECT value FROM local_key_values WHERE key = ?',
        variables: const <Variable<Object>>[
          Variable<String>(BusinessSqliteStore.productsKey),
        ],
      ).getSingle();
      final rawProducts = storedBeforeClose.read<String>('value');
      final decodedProducts = jsonDecode(rawProducts) as List<dynamic>;
      expect(
        decodedProducts.any(
          (item) => (item as Map<String, dynamic>)['id'] == productId,
        ),
        isTrue,
      );
      await fixture.close();

      fixture = (await tester.runAsync(
        () => M03Fixture.open(
          file: databaseFile,
          secureStorageValues: secureValues,
        ),
      ))!;

      final hydrated = fixture.store.products.singleWhere(
        (product) => product.id == productId,
      );
      expect(hydrated.name, 'M03 startup persisted product');
      expect(hydrated.code, 'M03-STARTUP-001');
      await tester.pumpWidget(m03App(ProductsPage(store: fixture.store)));
      await tester.pumpAndSettle();
      expect(find.text('M03 startup persisted product'), findsWidgets);
      final storedAfterOpen = await fixture.database.customSelect(
        'SELECT value FROM local_key_values WHERE key = ?',
        variables: const <Variable<Object>>[
          Variable<String>(BusinessSqliteStore.productsKey),
        ],
      ).getSingle();
      expect(storedAfterOpen.read<String>('value'), rawProducts);
    },
  );
}
