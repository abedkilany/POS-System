import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/sales/sales_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/purchase_item.dart';
import 'package:ventio/models/sale.dart';
import 'package:ventio/models/sale_item.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Future<AppStore> _openInvoiceShareFixture() async {
  final store = await support.readyPhase5SqliteStore();
  await store.catalog.addOrUpdateProduct(support.phase5Product(
    id: 'r17-w2-12-share-product',
    code: 'R17-SHARE',
    name: 'Share Retry Fixture',
    stock: 0,
    price: 10,
    cost: 4,
  ));
  await store.commerce.createPurchase(
    supplierId: 'r17-w2-12-supplier',
    supplierName: 'Retry Fixture Supplier',
    receiveNow: true,
    paymentMethod: 'Credit',
    paymentStatus: 'credit',
    items: const <PurchaseItem>[
      PurchaseItem(
        productId: 'r17-w2-12-share-product',
        productName: 'Share Retry Fixture',
        quantity: 4,
        unitCost: 4,
      ),
    ],
  );
  await store.commerce.createSale(
    customerId: 'r17-w2-12-customer',
    customerName: 'Share Retry Customer',
    paymentMethod: 'Credit',
    paymentStatus: 'credit',
    items: const <SaleItem>[
      SaleItem(
        productId: 'r17-w2-12-share-product',
        productName: 'Share Retry Fixture',
        quantity: 1,
        unitPrice: 10,
      ),
    ],
  );
  await store.security.applySessionUser(
    activeUser: const AppUser(
      id: 'r17-w2-12-export-user',
      fullName: 'Invoice Exporter',
      username: 'r17-exporter',
      passwordHash: '',
      roleId: 'r17-w2-12-export-role',
      extraPermissions: <String>{AppPermission.salesView, AppPermission.salesExport},
    ),
    currentRole: 'Invoice exporter',
    permissions: const <String>{AppPermission.salesView, AppPermission.salesExport},
    rememberLogin: false,
  );
  return store;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets('overlapping invoice share is coalesced and later accepted share is a new intent',
      (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    late AppStore store;
    late Sale sale;
    await tester.runAsync(() async {
      store = await _openInvoiceShareFixture();
      sale = (await LocalDatabaseService.getSalesFromSqlite())!.single;
    });
    final salesBefore = await tester.runAsync(LocalDatabaseService.getSalesFromSqlite);
    final beforeSale = salesBefore!.single;

    final firstShare = Completer<bool>();
    final sharedFiles = <Map<String, Object?>>[];
    const channel = MethodChannel('net.nfet.printing');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      if (call.method != 'sharePdf') return null;
      sharedFiles.add(Map<String, Object?>.from(call.arguments as Map));
      if (sharedFiles.length == 1) return firstShare.future;
      return true;
    });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
      if (!firstShare.isCompleted) firstShare.complete(true);
    });

    await tester.pumpWidget(MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
      home: Scaffold(body: SalesPage(store: store)),
    ));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final tr = AppLocalizations.of(tester.element(find.byType(SalesPage)));
    await tester.tap(find.text(tr.text('recent_invoices')));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await tester.tap(find.text(sale.invoiceNo));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final shareButton = find.widgetWithText(OutlinedButton, tr.text('share_pdf'));
    expect(shareButton, findsOneWidget);

    Future<void> waitForDispatchCount(int count) async {
      for (var frame = 0; frame < 30 && sharedFiles.length < count; frame += 1) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump();
      }
    }

    await tester.tap(shareButton);
    await waitForDispatchCount(1);
    expect(sharedFiles, hasLength(1));
    await tester.tap(shareButton);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(sharedFiles, hasLength(1));

    firstShare.complete(true);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump();
    await tester.tap(shareButton);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.text('Share invoice again?'), findsOneWidget);
    expect(sharedFiles, hasLength(1),
        reason: 'the accepted same intent stays suppressed until explicit confirmation');
    await tester.tap(find.text('Share again'));
    await waitForDispatchCount(2);
    expect(sharedFiles, hasLength(2));
    expect(sharedFiles.every((file) => file['name'] == '${sale.invoiceNo}.pdf'), isTrue);

    final salesAfter = await tester.runAsync(LocalDatabaseService.getSalesFromSqlite);
    final afterSale = salesAfter!.single;
    expect(afterSale.id, beforeSale.id);
    expect(afterSale.invoiceNo, beforeSale.invoiceNo);
    expect(afterSale.total, beforeSale.total);
    expect(afterSale.items.length, beforeSale.items.length);
  });
}
