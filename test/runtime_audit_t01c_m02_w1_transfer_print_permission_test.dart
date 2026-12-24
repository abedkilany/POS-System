import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/inventory/warehouse_transfer_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';
import 'package:ventio/models/warehouse_transfer_order.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Widget _transferHarness(AppStore store) => MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
      home: Scaffold(body: WarehouseTransferPage(store: store)),
    );

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  // Static T01c witness only; execution evidence remains NOT_RUN.
  testWidgets(
    'AUD-T01C-M02-W1-INV-026 transfer print is denied without warehouse management access',
    (tester) async {
      final store = await support.readyPhase5SqliteStore();
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm02-w1-transfer-print-manager',
          fullName: 'Transfer manager',
          username: 'm02-w1-transfer-print-manager',
          passwordHash: '',
          roleId: 'm02-w1-transfer-print-manager',
        ),
        currentRole: 'm02-w1-transfer-print-manager',
        permissions: const <String>{AppPermission.inventoryWarehousesManage},
        rememberLogin: false,
      );
      await store.catalog.addOrUpdateProduct(support.phase5Product(
        id: 'm02-w1-transfer-print-restricted-product',
        code: 'M02-W1-TPR',
        name: 'M02 W1 restricted print product',
        stock: 0,
      ));
      final source = await store.inventory.createWarehouse(
        name: 'M02 W1 restricted print source',
        code: 'M02-W1-RPS',
      );
      final destination = await store.inventory.createWarehouse(
        name: 'M02 W1 restricted print destination',
        code: 'M02-W1-RPD',
      );
      await store.inventory.adjustStock(
        productId: 'm02-w1-transfer-print-restricted-product',
        warehouseId: source.id,
        quantityDelta: 3,
        reason: 'M02 W1 restricted print fixture',
      );
      final order = await store.inventory.createWarehouseTransferOrder(
        fromWarehouseId: source.id,
        toWarehouseId: destination.id,
        items: const <WarehouseTransferOrderItem>[
          WarehouseTransferOrderItem(
            productId: 'm02-w1-transfer-print-restricted-product',
            productName: 'M02 W1 restricted print product',
            quantity: 1,
          ),
        ],
      );
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm02-w1-transfer-print-viewer',
          fullName: 'Inventory viewer',
          username: 'm02-w1-transfer-print-viewer',
          passwordHash: '',
          roleId: 'm02-w1-transfer-print-viewer',
        ),
        currentRole: 'm02-w1-transfer-print-viewer',
        permissions: const <String>{AppPermission.inventoryView},
        rememberLogin: false,
      );

      await tester.pumpWidget(_transferHarness(store));
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(
        tester.element(find.byType(WarehouseTransferPage)),
      );
      expect(find.text(tr.text('no_access_current_role')), findsOneWidget);
      expect(find.text(order.orderNo), findsNothing);
      expect(find.byTooltip('Print'), findsNothing);
      expect(find.byType(TextField), findsNothing);
      expect(find.text(tr.text('complete_transfer_order')), findsNothing);
    },
  );
}
