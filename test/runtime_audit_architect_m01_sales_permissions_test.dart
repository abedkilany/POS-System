import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/sales/sales_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/purchase_item.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

const _productId = 'm01-sales-permissions-product';
const _productName = 'M01 Permission Probe';
const _heldKey = 'sale_held_carts_v1';

Widget _wrap(Widget child) => MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const [Locale('en'), Locale('ar')],
      home: Scaffold(body: child),
    );

Future<AppStore> _openCart(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1400, 1000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final store = (await tester.runAsync(() async {
    final store = await support.readyPhase5SqliteStore();
    await store.catalog.addOrUpdateProduct(support.phase5Product(
      id: _productId, code: 'M01-PERM', name: _productName,
      stock: 0, price: 12, cost: 4,
    ));
    await store.commerce.createPurchase(
      supplierId: 'm01-permission-supplier',
      supplierName: 'Permission supplier',
      receiveNow: true,
      paymentMethod: 'Credit',
      paymentStatus: 'credit',
      items: const [PurchaseItem(
        productId: _productId, productName: _productName,
        quantity: 8, unitCost: 4,
      )],
    );
    return store;
  }))!;
  expect(store.security.canSell, isTrue);
  await tester.pumpWidget(_wrap(SalesPage(store: store)));
  await tester.pumpAndSettle(const Duration(milliseconds: 100));
  await tester.tap(find.text(_productName).first);
  await tester.pumpAndSettle(const Duration(milliseconds: 100));
  expect(_quantity(), findsOneWidget);
  expect(tester.widget<TextFormField>(_quantity()).initialValue, '1');
  return store;
}

Finder _quantity() => find.byWidgetPredicate((widget) =>
    widget is TextFormField &&
    widget.key is ValueKey<String> &&
    (widget.key as ValueKey<String>).value.startsWith('cart_quantity_${_productId}_'));

Future<void> _applySalesViewer(WidgetTester tester, AppStore store) async {
  await tester.runAsync(() async {
    await store.security.applySessionUser(
      activeUser: const AppUser(
          id: 'm01-sales-viewer', fullName: 'M01 Sales Viewer',
          username: 'm01-sales-viewer', passwordHash: '',
          roleId: 'm01-sales-viewer-role'),
      currentRole: 'M01 sales viewer',
      permissions: const <String>{AppPermission.salesView},
      rememberLogin: false,
    );
  });
  await tester.pumpAndSettle(const Duration(milliseconds: 100));
  expect(store.security.canSell, isFalse);
}

Finder _quantityText() => find.descendant(
    of: _quantity(), matching: find.byType(TextField));

Future<num?> _stock(WidgetTester tester, AppStore store) =>
    tester.runAsync(() => store.inventory.totalStockFromSqlite(_productId));

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'AUD-T01C-M01-SAL003-PERMISSION sales viewer cannot restore a held cart',
    (tester) async {
      final store = await _openCart(tester);
      final tr = AppLocalizations.of(tester.element(find.byType(SalesPage)));
      await tester.tap(find.widgetWithText(TextButton, tr.text('hold')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, 'Held permission probe');
      await tester.tap(find.widgetWithText(FilledButton, tr.text('hold')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final restore = find.widgetWithText(TextButton, '${tr.text('restore')} (1)');
      expect(restore, findsOneWidget);
      final staleRestore = tester.widget<TextButton>(restore).onPressed!;
      final heldBefore = await tester.runAsync(() async => LocalDatabaseService.getString(_heldKey));
      expect(heldBefore, contains('Held permission probe'));
      expect(_quantity(), findsNothing);

      await _applySalesViewer(tester, store);
      expect(tester.widget<TextButton>(restore).onPressed, isNull);
      staleRestore();
      await tester.pumpAndSettle();
      expect(restore, findsOneWidget);
      expect(find.text('Held permission probe'), findsNothing);
      expect(_quantity(), findsNothing);
      expect(await tester.runAsync(() async => LocalDatabaseService.getString(_heldKey)), heldBefore);
      expect(await _stock(tester, store), 8);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'AUD-T01C-M01-SAL016-PERMISSION sales viewer cannot change cart quantity',
    (tester) async {
      final store = await _openCart(tester);
      final increase = find.widgetWithIcon(IconButton, Icons.add_circle_outline);
      final decrease = find.widgetWithIcon(IconButton, Icons.remove_circle_outline);
      final staleIncrease = tester.widget<IconButton>(increase).onPressed!;
      final staleDecrease = tester.widget<IconButton>(decrease).onPressed!;
      final staleSubmit = tester.widget<TextField>(_quantityText()).onSubmitted!;
      staleIncrease();
      await tester.pumpAndSettle();
      expect(tester.widget<TextFormField>(_quantity()).initialValue, '2');

      // Capture active row callbacks at the actual quantity 2.
      final inc = tester.widget<IconButton>(increase).onPressed!;
      final dec = tester.widget<IconButton>(decrease).onPressed!;
      final submit = tester.widget<TextField>(_quantityText()).onSubmitted!;
      await _applySalesViewer(tester, store);
      expect(tester.widget<IconButton>(increase).onPressed, isNull);
      expect(tester.widget<IconButton>(decrease).onPressed, isNull);
      expect(tester.widget<TextField>(_quantityText()).onSubmitted, isNull);
      expect(tester.widget<TextField>(_quantityText()).readOnly, isTrue);
      inc();
      dec();
      submit('7');
      staleDecrease();
      staleSubmit('6');
      await tester.pumpAndSettle();
      expect(tester.widget<TextFormField>(_quantity()).initialValue, '2');
      expect(await _stock(tester, store), 8);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'AUD-T01C-M01-SAL017-PERMISSION sales viewer cannot remove a cart line',
    (tester) async {
      final store = await _openCart(tester);
      final remove = find.widgetWithIcon(IconButton, Icons.delete_outline);
      final decrease = find.widgetWithIcon(IconButton, Icons.remove_circle_outline);
      final staleRemove = tester.widget<IconButton>(remove).onPressed!;
      final staleDecrease = tester.widget<IconButton>(decrease).onPressed!;
      await _applySalesViewer(tester, store);
      expect(tester.widget<IconButton>(remove).onPressed, isNull);
      staleRemove();
      // Two stale decrements at quantity 1 must not invoke the two-step delete.
      staleDecrease();
      staleDecrease();
      await tester.pumpAndSettle();
      expect(_quantity(), findsOneWidget);
      expect(tester.widget<TextFormField>(_quantity()).initialValue, '1');
      expect(await _stock(tester, store), 8);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
