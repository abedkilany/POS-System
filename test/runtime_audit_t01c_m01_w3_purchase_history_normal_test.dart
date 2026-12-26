import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/utils/currency_utils.dart';
import 'package:ventio/features/purchases/purchase_workstation_page.dart';
import 'package:ventio/models/purchase_item.dart';
import 'package:ventio/models/supplier.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  // AUD-T01C-M01-W3-PUR013-NORMAL
  testWidgets('workstation history displays the persisted purchase summary',
      (tester) async {
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final store = await support.readyPhase5SqliteStore();
    const productId = 'm01-w3-pur013-history-product';
    const supplierId = 'm01-w3-pur013-history-supplier';
    await store.catalog.addOrUpdateProduct(
      support.phase5Product(
        id: productId,
        code: 'M01-W3-PUR013-HISTORY',
        name: 'Purchase history audit product',
        stock: 0,
        price: 15,
        cost: 6,
      ),
    );
    await store.commerce.addOrUpdateSupplier(
      const Supplier(
        id: supplierId,
        name: 'Purchase history audit supplier',
        phone: '',
        address: '',
        notes: '',
      ),
    );
    final purchase = await store.commerce.createPurchase(
      supplierId: supplierId,
      supplierName: 'Purchase history audit supplier',
      items: const <PurchaseItem>[
        PurchaseItem(
          productId: productId,
          productName: 'Purchase history audit product',
          quantity: 3,
          unitCost: 6,
        ),
      ],
      receiveNow: false,
      paymentStatus: 'credit',
      paymentMethod: 'Credit',
    );
    final durablePurchase = await SqliteMigrationManager.database!.customSelect(
      'SELECT purchase_no, supplier_name, status FROM purchases WHERE id = ?',
      variables: <Variable<Object>>[Variable<String>(purchase.id)],
    ).getSingle();
    final durableLine = await SqliteMigrationManager.database!.customSelect(
      'SELECT product_id, product_name, quantity, unit_cost '
      'FROM purchase_items WHERE purchase_id = ?',
      variables: <Variable<Object>>[Variable<String>(purchase.id)],
    ).getSingle();
    // AUD-T01C-M01-W3-PUR013-PHYSICAL-READS-WRITES
    final durableLineSummary =
        await SqliteMigrationManager.database!.customSelect(
      'SELECT COUNT(*) AS row_count, '
      'CAST(COALESCE(SUM(quantity * unit_cost), 0) AS REAL) AS subtotal '
      'FROM purchase_items WHERE purchase_id = ?',
      variables: <Variable<Object>>[Variable<String>(purchase.id)],
    ).getSingle();
    expect(durablePurchase.read<String>('purchase_no'), purchase.purchaseNo);
    expect(durablePurchase.read<String>('supplier_name'),
        'Purchase history audit supplier');
    expect(durablePurchase.read<String>('status'), 'Draft');
    expect(durableLine.read<String>('product_id'), productId);
    expect(durableLine.read<double>('quantity'), 3);
    expect(durableLine.read<double>('unit_cost'), 6);
    expect(durableLineSummary.read<int>('row_count'), 1);
    expect(durableLineSummary.read<double>('subtotal'), 18);

    await tester.pumpWidget(MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
      home: PurchaseWorkstationPage(store: store),
    ));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final tr = AppLocalizations.of(
      tester.element(find.byType(PurchaseWorkstationPage)),
    );
    await tester.tap(find.byTooltip(tr.text('purchase_invoice')));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));

    expect(
      find.text('${purchase.purchaseNo} · Purchase history audit supplier'),
      findsOneWidget,
    );
    expect(find.text('Draft · 1 ${tr.text('items')}'), findsOneWidget);
    expect(
      find.text(formatUsdReferenceAmount(
          durableLineSummary.read<double>('subtotal'), store.runtime.profile)),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });
}
