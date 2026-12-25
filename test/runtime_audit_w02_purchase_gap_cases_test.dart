import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/localization/localized_domain_exception.dart';
import 'package:ventio/core/services/purchase_pdf_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/utils/currency_utils.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/purchases/purchase_workstation_page.dart';
import 'package:ventio/features/purchases/purchases_page.dart';
import 'package:ventio/features/cash/cash_page.dart';
import 'package:ventio/models/purchase.dart';
import 'package:ventio/models/purchase_item.dart';
import 'package:ventio/models/supplier.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/sensitive_action.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

const _productId = 'audit-w02-gap-product';
const _supplierId = 'audit-w02-gap-supplier';
const _refundDrawerCode = 'AUD-W02-RETURN-REFUND';

Future<void> _openW02RefundDrawer(AppStore store) async {
  await AccountingService.createCashLocation(
    name: 'W02 purchase return refund drawer',
    type: 'cash_drawer',
    code: _refundDrawerCode,
    isDefault: true,
    storeId: store.runtime.identity.storeId,
    branchId: store.runtime.identity.branchId,
    deviceId: store.sync.deviceId,
    createdBy: 'W02 audit owner',
  );
  final row = await SqliteMigrationManager.database!.customSelect(
    "SELECT id FROM cash_locations WHERE code = ? AND deleted_at = '' LIMIT 1",
    variables: const <Variable<Object>>[
      Variable<String>(_refundDrawerCode),
    ],
  ).getSingle();
  final drawerId = row.read<String>('id');
  await AccountingService.recordOpeningCashLocationBalance(
    cashLocationId: drawerId,
    amount: 100,
    storeId: store.runtime.identity.storeId,
    branchId: store.runtime.identity.branchId,
    createdBy: 'W02 audit owner',
    notes: 'Disposable W02 refund fixture',
  );
  await AccountingService.openCashDrawer(
    authorization: store,
    drawerNo: _refundDrawerCode,
    openingBalance: 100,
    cashLocationId: drawerId,
    openedBy: 'W02 audit owner',
    openedByUserId: store.security.activeUser!.id,
    storeId: store.runtime.identity.storeId,
    branchId: store.runtime.identity.branchId,
    deviceId: store.sync.deviceId,
  );
}

Future<AppStore> _readyStore() async {
  final store = await support.readyPhase5SqliteStore();
  await store.catalog.addOrUpdateProduct(
    support.phase5Product(
      id: _productId,
      code: 'AUD-W02-GAP',
      stock: 0,
      price: 17,
      cost: 6,
    ),
  );
  return store;
}

const _twoUnits = <PurchaseItem>[
  PurchaseItem(
    productId: _productId,
    productName: 'W02 fixture product',
    quantity: 2,
    unitCost: 6,
  ),
];

Future<int> _rowCount(String table, String where, List<Object> values) async {
  final row = await SqliteMigrationManager.database!.customSelect(
    'SELECT COUNT(*) AS n FROM $table WHERE $where',
    variables: values.map((value) => Variable<Object>(value)).toList(),
  ).getSingle();
  return (row.data['n'] as num).toInt();
}

Future<AppStore> _restartW02StoreFromExistingSqlite() async {
  await support.shutdownPhase5SqliteStoreForTesting();
  final status =
      await SqliteMigrationManager.initializeFromExistingSqliteIfValidated();
  final db = SqliteMigrationManager.database;
  if (!status.sqliteFoundationReady || db == null) {
    throw StateError('W02 SQLite restart did not restore the validated store.');
  }
  await LocalDatabaseService.useSqliteDatabaseForTesting(db);
  await LocalDatabaseService.initialize();
  final store = AppStore();
  await store.runtime.initialize();
  if (!await store.security.login('owner', 'OwnerPass123')) {
    throw StateError('W02 owner session did not restore after SQLite restart.');
  }
  await store.security.applySessionUser(
    activeUser: store.security.activeUser!,
    currentRole: 'Admin',
    permissions: Set<String>.from(AppPermission.all),
    rememberLogin: true,
  );
  await store.runtime.ensureHeavyDataLoaded(failOnError: true);
  return store;
}

Future<Purchase> _draft(AppStore store) => store.commerce.createPurchase(
      supplierId: _supplierId,
      supplierName: 'W02 supplier',
      items: _twoUnits,
      receiveNow: false,
      paymentStatus: 'credit',
      paymentMethod: 'Credit',
    );

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  // AUD-T01C-W02-032, AUD-T01C-W02-033, and AUD-T01C-W02-098.
  testWidgets('purchase workstation clear cart removes only transient lines',
      (tester) async {
    final store = await _readyStore();
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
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

    await tester.tap(find.text('W02 fixture product').first);
    await tester.pumpAndSettle();
    final quantityField = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(TextField),
    ).at(0);
    final costField = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(TextField),
    ).at(1);
    await tester.enterText(quantityField, '3');
    await tester.enterText(costField, '6');
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byIcon(Icons.add),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('W02 fixture product'), findsNWidgets(2));

    final clearLabel = AppLocalizations.of(
      tester.element(find.byType(PurchaseWorkstationPage)),
    ).text('clear_cart');
    await tester.tap(find.byTooltip(clearLabel));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, clearLabel));
    await tester.pumpAndSettle();

    expect(find.text('W02 fixture product'), findsOneWidget);
    expect(await _rowCount('purchases', '1 = 1', const []), 0);
    expect(await store.inventory.totalStockFromSqlite(_productId), 0);
    // AUD-T01C-W02-098: clearing an already empty cart is a safe no-op.
    await tester.tap(find.byTooltip(clearLabel));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('workstation suppresses a second in-flight draft submission',
      (tester) async {
    final store = await _readyStore();
    await store.commerce.addOrUpdateSupplier(const Supplier(
      id: _supplierId,
      name: 'W02 supplier',
      phone: '555-0200',
      address: 'Audit address',
      notes: '',
    ));
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const [Locale('en'), Locale('ar')],
      home: PurchaseWorkstationPage(store: store),
    ));
    await tester.pumpAndSettle();
    final tr = AppLocalizations.of(
      tester.element(find.byType(PurchaseWorkstationPage)),
    );
    final supplier = find.widgetWithText(
      DropdownButtonFormField<String>,
      tr.text('supplier'),
    );
    await tester.tap(supplier);
    await tester.pumpAndSettle();
    await tester.tap(find.text('W02 supplier').last);
    await tester.pumpAndSettle();

    await tester.tap(find.text('W02 fixture product').first);
    await tester.pumpAndSettle();
    final dialog = find.byType(AlertDialog);
    final fields = find.descendant(of: dialog, matching: find.byType(TextField));
    await tester.enterText(fields.at(0), '3');
    await tester.enterText(fields.at(1), '6');
    await tester.tap(find.descendant(of: dialog, matching: find.byIcon(Icons.add)));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(SwitchListTile, tr.text('receive_now')));
    await tester.pumpAndSettle();
    final save = find.widgetWithText(FilledButton, tr.text('draft'));
    await tester.ensureVisible(save);
    final submitDraft = tester.widget<FilledButton>(save).onPressed!;
    submitDraft();
    submitDraft();
    await tester.pumpAndSettle();

    final draft = store.commerce.purchases.single;
    expect(draft.isDraft, isTrue);
    expect(draft.supplierId, _supplierId);
    expect(draft.subtotal, 18);
    expect(await _rowCount('purchases', '1 = 1', const []), 1);
    expect(await _rowCount('purchase_items', 'purchase_id = ?', [draft.id]), 1);
    expect(await store.inventory.totalStockFromSqlite(_productId), 0);
  });

  // AUD-T01C-W02-034 through AUD-T01C-W02-040, AUD-T01C-W02-057,
  // AUD-T01C-W02-068 through AUD-T01C-W02-074, AUD-T01C-W02-097,
  // AUD-T01C-W02-100, and AUD-T01C-W02-116.
  testWidgets('purchase dialog adds edits and removes draft lines',
      (tester) async {
    final store = await _readyStore();
    await store.commerce.addOrUpdateSupplier(
      const Supplier(
        id: _supplierId,
        name: 'W02 supplier',
        phone: '555-0200',
        address: 'Audit address',
        notes: '',
      ),
    );
    await store.catalog.addOrUpdateProduct(
      support.phase5Product(
        id: 'audit-w02-other-product',
        code: 'AUD-W02-OTHER',
        name: 'W02 other product',
        stock: 0,
        price: 9,
        cost: 4,
      ),
    );
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
      home: PurchasesPage(store: store),
    ));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final pageContext = tester.element(find.byType(PurchasesPage));
    final tr = AppLocalizations.of(pageContext);
    await tester.tap(find.text(tr.text('new_purchase')).first);
    await tester.pumpAndSettle();
    // AUD-T01C-W02-097: no line-removal target exists before selection.
    expect(find.byIcon(Icons.delete_outline), findsNothing);

    final supplierField = find.byWidgetPredicate(
      (widget) =>
          widget is DropdownButtonFormField<String> &&
          widget.decoration.labelText == tr.text('supplier'),
    );
    await tester.tap(supplierField.last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('W02 supplier').last);
    await tester.pumpAndSettle();

    Future<void> addLine(
      String quantity,
      String cost, {
      String productName = 'W02 fixture product',
    }) async {
      await tester.tap(find.text(tr.text('search_product')).last);
      await tester.pumpAndSettle();
      await tester.tap(find.text(productName).last);
      await tester.pumpAndSettle();
      final qty = find.byWidgetPredicate(
        (widget) =>
            widget is TextFormField &&
            widget.decoration?.labelText == tr.text('quantity'),
      ).last;
      final unitCost = find.byWidgetPredicate(
        (widget) =>
            widget is TextFormField &&
            widget.decoration?.labelText == tr.text('unit_cost'),
      ).last;
      await tester.enterText(qty, quantity);
      await tester.enterText(unitCost, cost);
      await tester.tap(find.text(tr.text('add_product_to_purchase')).last);
      await tester.pumpAndSettle();
    }

    await addLine('0', '6');
    expect(find.byTooltip(tr.text('edit')), findsNothing);
    expect(
      find.text(
        '${tr.text('total')}: ${formatUsdReferenceAmount(0, store.runtime.profile)}',
      ),
      findsOneWidget,
    );
    expect(await _rowCount('purchase_items', '1 = 1', const []), 0);
    await addLine('2', '6');
    expect(find.text('W02 fixture product'), findsOneWidget);
    await tester.tap(find.byTooltip(tr.text('edit')).last);
    await tester.pumpAndSettle();
    final editQty = find.byWidgetPredicate(
      (widget) =>
          widget is TextFormField &&
          widget.decoration?.labelText == tr.text('quantity'),
    ).last;
    final editCost = find.byWidgetPredicate(
      (widget) =>
          widget is TextFormField &&
          widget.decoration?.labelText == tr.text('unit_cost'),
    ).last;
    await tester.enterText(editQty, '0');
    await tester.enterText(editCost, '7');
    await tester.tap(find.text(tr.text('save')).last);
    await tester.pumpAndSettle();
    expect(find.text(tr.text('edit_purchase_line')), findsOneWidget);
    expect(find.text('W02 fixture product'), findsOneWidget);
    expect(
      find.text(
        '${tr.text('total')}: ${formatUsdReferenceAmount(12, store.runtime.profile)}',
      ),
      findsOneWidget,
    );
    await tester.enterText(editQty, '3');
    await tester.enterText(editCost, '7');
    await tester.tap(find.text(tr.text('save')).last);
    await tester.pumpAndSettle();
    expect(find.text('3'), findsOneWidget);
    expect(find.textContaining('21'), findsOneWidget);

    await tester.tap(find.byTooltip(tr.text('edit')).last);
    await tester.pumpAndSettle();
    final revertQty = find.byWidgetPredicate(
      (widget) =>
          widget is TextFormField &&
          widget.decoration?.labelText == tr.text('quantity'),
    ).last;
    final revertCost = find.byWidgetPredicate(
      (widget) =>
          widget is TextFormField &&
          widget.decoration?.labelText == tr.text('unit_cost'),
    ).last;
    await tester.enterText(revertQty, '2');
    await tester.enterText(revertCost, '6');
    await tester.tap(find.text(tr.text('save')).last);
    await tester.pumpAndSettle();
    expect(find.text('2'), findsOneWidget);
    expect(find.textContaining('12'), findsOneWidget);

    await addLine('1', '4', productName: 'W02 other product');
    await tester.tap(find.byIcon(Icons.delete_outline).first);
    await tester.pumpAndSettle();
    expect(find.text('W02 fixture product'), findsNothing);
    expect(find.text('W02 other product'), findsOneWidget);
    expect(
      find.text(
        '${tr.text('total')}: ${formatUsdReferenceAmount(4, store.runtime.profile)}',
      ),
      findsOneWidget,
    );
    expect(await _rowCount('purchases', '1 = 1', const []), 0);
    expect(await store.inventory.totalStockFromSqlite(_productId), 0);
    expect(
      await store.inventory.totalStockFromSqlite('audit-w02-other-product'),
      0,
    );
    await addLine('2', '6');
    expect(find.text('W02 fixture product'), findsOneWidget);
    expect(find.text('W02 other product'), findsOneWidget);
    expect(
      find.text(
        '${tr.text('total')}: ${formatUsdReferenceAmount(16, store.runtime.profile)}',
      ),
      findsOneWidget,
    );
    await tester.tap(find.byIcon(Icons.delete_outline).last);
    await tester.pumpAndSettle();
    expect(find.text('W02 fixture product'), findsNothing);
    expect(find.text('W02 other product'), findsOneWidget);
    expect(
      find.text(
        '${tr.text('total')}: ${formatUsdReferenceAmount(4, store.runtime.profile)}',
      ),
      findsOneWidget,
    );
    // AUD-T01C-W02-100.
    await tester.tap(find.byIcon(Icons.delete_outline).last);
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.delete_outline), findsNothing);
    expect(
      find.text(
        '${tr.text('total')}: ${formatUsdReferenceAmount(0, store.runtime.profile)}',
      ),
      findsOneWidget,
    );
    expect(await _rowCount('purchases', '1 = 1', const []), 0);
    expect(await _rowCount('purchase_items', '1 = 1', const []), 0);
    expect(await store.inventory.totalStockFromSqlite(_productId), 0);
    expect(
      await store.inventory.totalStockFromSqlite('audit-w02-other-product'),
      0,
    );

    await addLine('2', '6');
    await tester.tap(find.text(tr.text('save')).last);
    await tester.pumpAndSettle();
    final saved = store.commerce.purchases.single;
    expect(saved.isDraft, isTrue);
    expect(saved.items.single.quantity, 2);
    expect(saved.items.single.unitCost, 6);
    expect(saved.subtotal, 12);
    expect(await store.inventory.totalStockFromSqlite(_productId), 0);
    final persistedLines = await SqliteMigrationManager.database!.customSelect(
      'SELECT product_id, quantity, unit_cost FROM purchase_items WHERE purchase_id = ?',
      variables: <Variable<Object>>[Variable<String>(saved.id)],
    ).get();
    expect(persistedLines, hasLength(1));
    expect(persistedLines.single.read<String>('product_id'), _productId);
    expect(persistedLines.single.read<double>('quantity'), 2);
    expect(persistedLines.single.read<double>('unit_cost'), 6);
    final persistedSubtotal = persistedLines.fold<double>(
      0,
      (subtotal, line) => subtotal +
          line.read<double>('quantity') * line.read<double>('unit_cost'),
    );
    expect(persistedSubtotal, 12);
    expect(saved.subtotal, persistedSubtotal);
  });

  test('purchase creation rejects a zero-quantity line without writes',
      () async {
    final store = await _readyStore();
    await store.commerce.addOrUpdateSupplier(
      const Supplier(
        id: _supplierId,
        name: 'W02 supplier',
        phone: '555-0200',
        address: 'Audit address',
        notes: '',
      ),
    );

    await expectLater(
      store.commerce.createPurchase(
        supplierId: _supplierId,
        supplierName: 'W02 supplier',
        items: const <PurchaseItem>[
          PurchaseItem(
            productId: _productId,
            productName: 'W02 fixture product',
            quantity: 0,
            unitCost: 6,
          ),
        ],
        receiveNow: true,
        paymentStatus: 'paid',
        paymentMethod: 'Cash',
      ),
      throwsA(isA<ArgumentError>()),
    );
    expect(await _rowCount('purchases', '1 = 1', const []), 0);
    expect(await _rowCount('purchase_items', '1 = 1', const []), 0);
    expect(await store.inventory.totalStockFromSqlite(_productId), 0);
  });

  // AUD-T01C-W02-041 through AUD-T01C-W02-043, AUD-T01C-W02-112,
  // and AUD-T01C-W02-122.
  testWidgets('duplicate purchase creates a separate editable draft',
      (tester) async {
    final store = await _readyStore();
    await store.commerce.addOrUpdateSupplier(
      const Supplier(
        id: _supplierId,
        name: 'W02 supplier',
        phone: '555-0200',
        address: 'Audit address',
        notes: '',
      ),
    );
    final source = await _draft(store);
    expect(source.items.single.quantity, 2);
    expect(source.items.single.unitCost, 6);
    expect(source.subtotal, 12);
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
      home: PurchasesPage(store: store),
    ));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final pageContext = tester.element(find.byType(PurchasesPage));
    final tr = AppLocalizations.of(pageContext);
    await tester.tap(find.textContaining(source.purchaseNo).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text(tr.text('duplicate_purchase')).last);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, tr.text('save')).last);
    await tester.pumpAndSettle();

    final savedPurchases = store.commerce.purchases;
    expect(savedPurchases, hasLength(2));
    final duplicate = savedPurchases.singleWhere(
      (purchase) => purchase.id != source.id,
    );
    expect(duplicate.isDraft, isTrue);
    expect(duplicate.purchaseNo, isNot(source.purchaseNo));
    expect(duplicate.supplierId, source.supplierId);
    expect(duplicate.warehouseId, source.warehouseId);
    expect(duplicate.items.single.productId, source.items.single.productId);
    expect(duplicate.items.single.quantity, source.items.single.quantity);
    expect(duplicate.items.single.unitCost, 6);
    expect(duplicate.subtotal, 12);
    expect(await _rowCount('purchases', '1 = 1', const []), 2);
    expect(
      await _rowCount('purchase_items', 'purchase_id = ?', <Object>[duplicate.id]),
      1,
    );
    final persistedLine = await SqliteMigrationManager.database!.customSelect(
      'SELECT quantity, unit_cost FROM purchase_items WHERE purchase_id = ?',
      variables: <Variable<Object>>[Variable<String>(duplicate.id)],
    ).getSingle();
    expect(persistedLine.read<double>('quantity'), 2);
    expect(persistedLine.read<double>('unit_cost'), 6);
    expect(
      persistedLine.read<double>('quantity') *
          persistedLine.read<double>('unit_cost'),
      12,
    );
    expect(await store.inventory.totalStockFromSqlite(_productId), 0);
  });

  // AUD-T01C-W02-059, AUD-T01C-W02-060, and AUD-T01C-W02-105
  // through AUD-T01C-W02-107.
  testWidgets('purchase print and duplicate actions require grants',
      (tester) async {
    final store = await _readyStore();
    await store.commerce.addOrUpdateSupplier(
      const Supplier(
        id: _supplierId,
        name: 'W02 supplier',
        phone: '555-0200',
        address: 'Audit address',
        notes: '',
      ),
    );
    final purchase = await _draft(store);
    expect(
      await store.security.authorizeSensitiveAction(
        action: SensitiveAction.rolesManage,
        password: 'OwnerPass123',
      ),
      isTrue,
    );
    await store.security.addOrUpdateRole(
      const UserRole(
        id: 'audit-w02-view-only-role',
        name: 'W02 purchase view only',
        permissions: <String>{AppPermission.purchasesView},
      ),
    );
    expect(
      await store.security.authorizeSensitiveAction(
        action: SensitiveAction.usersManage,
        password: 'OwnerPass123',
      ),
      isTrue,
    );
    await store.security.addOrUpdateUser(
      const AppUser(
        id: 'audit-w02-view-only-user',
        fullName: 'W02 purchase viewer',
        username: 'audit_w02_viewer',
        passwordHash: '',
        roleId: 'audit-w02-view-only-role',
      ),
      password: 'AuditW02View123',
    );
    expect(await store.security.login('audit_w02_viewer', 'AuditW02View123'),
        isTrue);
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
      home: PurchasesPage(store: store),
    ));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final tr = AppLocalizations.of(tester.element(find.byType(PurchasesPage)));
    final newPurchaseButton = find.widgetWithText(
      FilledButton,
      tr.text('new_purchase'),
    );
    expect(newPurchaseButton, findsOneWidget);
    expect(tester.widget<FilledButton>(newPurchaseButton).onPressed, isNull);
    await tester.tap(find.textContaining(purchase.purchaseNo).first);
    await tester.pumpAndSettle();
    expect(find.text(tr.text('print_invoice')), findsNothing);
    expect(find.text(tr.text('edit_purchase')), findsNothing);
    expect(find.text(tr.text('edit_purchase_line')), findsNothing);
    expect(find.text(tr.text('duplicate_purchase')), findsOneWidget);
    await tester.tap(find.text(tr.text('duplicate_purchase')).last);
    await tester.pumpAndSettle();
    expect(find.text(tr.text('save')), findsNothing);
    expect(store.commerce.purchases, hasLength(1));
    expect(await _rowCount('purchases', '1 = 1', const []), 1);
  });

  // AUD-T01C-M01-W2-PUR014-PERM: a persisted received purchase keeps its
  // print action unavailable to a role that can view purchase records only.
  testWidgets(
      'received purchase invoice print stays hidden for view-only role',
      (tester) async {
    final store = await _readyStore();
    await store.commerce.addOrUpdateSupplier(
      const Supplier(
        id: _supplierId,
        name: 'W02 supplier',
        phone: '555-0200',
        address: 'Audit address',
        notes: '',
      ),
    );
    final purchase = await store.commerce.createPurchase(
      supplierId: _supplierId,
      supplierName: 'W02 supplier',
      items: _twoUnits,
      receiveNow: true,
      paymentStatus: 'credit',
      paymentMethod: 'Credit',
    );
    expect(purchase.isDraft, isFalse);
    expect(await store.commerce.reloadPurchaseFromSqlite(purchase.id), isNotNull);

    expect(
      await store.security.authorizeSensitiveAction(
        action: SensitiveAction.rolesManage,
        password: 'OwnerPass123',
      ),
      isTrue,
    );
    await store.security.addOrUpdateRole(
      const UserRole(
        id: 'audit-w02-purchase-print-view-only-role',
        name: 'W02 purchase record viewer',
        permissions: <String>{AppPermission.purchasesView},
      ),
    );
    expect(
      await store.security.authorizeSensitiveAction(
        action: SensitiveAction.usersManage,
        password: 'OwnerPass123',
      ),
      isTrue,
    );
    await store.security.addOrUpdateUser(
      const AppUser(
        id: 'audit-w02-purchase-print-view-only-user',
        fullName: 'W02 purchase viewer',
        username: 'audit_w02_purchase_print_viewer',
        passwordHash: '',
        roleId: 'audit-w02-purchase-print-view-only-role',
      ),
      password: 'AuditW02PrintView123',
    );
    expect(
      await store.security.login(
        'audit_w02_purchase_print_viewer',
        'AuditW02PrintView123',
      ),
      isTrue,
    );

    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
      home: PurchasesPage(store: store),
    ));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final tr = AppLocalizations.of(tester.element(find.byType(PurchasesPage)));
    await tester.tap(find.textContaining(purchase.purchaseNo).first);
    await tester.pumpAndSettle();
    expect(find.text(tr.text('print_invoice')), findsNothing);
    expect(find.text(tr.text('edit_purchase')), findsNothing);
    expect(await _rowCount('purchases', 'id = ?', <Object>[purchase.id]), 1);
    expect(
      await _rowCount(
        'purchase_items',
        'purchase_id = ?',
        <Object>[purchase.id],
      ),
      1,
    );
  });

  testWidgets('purchase creation stays unavailable without manage permission',
      (tester) async {
    final store = await _readyStore();
    await store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'audit-w02-no-purchase-manage-user',
        fullName: 'W02 purchase viewer',
        username: 'audit_w02_no_purchase_manage',
        roleId: 'audit-w02-no-purchase-manage-role',
        passwordHash: '',
      ),
      currentRole: 'W02 purchase viewer',
      permissions: const <AppPermission>{AppPermission.purchasesView},
      rememberLogin: false,
    );
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
      home: PurchasesPage(store: store),
    ));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final tr = AppLocalizations.of(tester.element(find.byType(PurchasesPage)));
    final createButton = find.widgetWithText(
      FilledButton,
      tr.text('new_purchase'),
    );
    expect(createButton, findsOneWidget);
    expect(tester.widget<FilledButton>(createButton).onPressed, isNull);
    await tester.tap(createButton);
    await tester.pumpAndSettle();

    expect(find.byType(AlertDialog), findsNothing);
    expect(await _rowCount('purchases', '1 = 1', const []), 0);
    expect(await _rowCount('purchase_items', '1 = 1', const []), 0);
  });

  // AUD-T01C-W02-067.
  testWidgets('cash page disables supplier return refund without payment grant',
      (tester) async {
    final store = await _readyStore();
    await _openW02RefundDrawer(store);
    final source = await store.commerce.createPurchase(
      supplierId: _supplierId,
      supplierName: 'W02 supplier',
      items: _twoUnits,
      receiveNow: true,
      paymentStatus: 'credit',
      paymentMethod: 'Credit',
    );
    expect(
      await store.security.authorizeSensitiveAction(
        action: SensitiveAction.purchaseReverse,
        password: 'OwnerPass123',
      ),
      isTrue,
    );
    await store.commerce.createPurchaseReturn(
      sourcePurchaseId: source.id,
      items: <PurchaseItem>[
        PurchaseItem(
          sourceLineId: source.items.single.lineId,
          productId: _productId,
          productName: source.items.single.productName,
          quantity: 1,
          unitCost: source.items.single.unitCost,
        ),
      ],
      reason: 'W02 return refund permission fixture',
    );
    expect(
      await store.security.authorizeSensitiveAction(
        action: SensitiveAction.rolesManage,
        password: 'OwnerPass123',
      ),
      isTrue,
    );
    await store.security.addOrUpdateRole(
      const UserRole(
        id: 'audit-w02-cash-view-role',
        name: 'W02 cash view without supplier payment',
        permissions: <String>{AppPermission.cashBoxView, AppPermission.cashBoxManage},
      ),
    );
    expect(
      await store.security.authorizeSensitiveAction(
        action: SensitiveAction.usersManage,
        password: 'OwnerPass123',
      ),
      isTrue,
    );
    await store.security.addOrUpdateUser(
      const AppUser(
        id: 'audit-w02-cash-viewer',
        fullName: 'W02 cash viewer',
        username: 'audit_w02_cash_viewer',
        passwordHash: '',
        roleId: 'audit-w02-cash-view-role',
      ),
      password: 'AuditW02Cash123',
    );
    expect(await store.security.login('audit_w02_cash_viewer', 'AuditW02Cash123'),
        isTrue);
    final cashRowsBefore =
        await _rowCount('cash_ledger_transactions', '1 = 1', const []);

    await tester.pumpWidget(MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
      home: CashPage(store: store),
    ));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final refundButton = find.widgetWithText(
      OutlinedButton,
      'Purchase return refund',
    );
    expect(refundButton, findsOneWidget);
    expect(tester.widget<OutlinedButton>(refundButton).onPressed, isNull);
    expect(
      await _rowCount('cash_ledger_transactions', '1 = 1', const []),
      cashRowsBefore,
    );
  });

  // AUD-T01C-W02-117 through AUD-T01C-W02-119.
  testWidgets('unsaved purchase line operations do not survive AppStore restart',
      (tester) async {
    final store = await _readyStore();
    await store.commerce.addOrUpdateSupplier(
      const Supplier(
        id: _supplierId,
        name: 'W02 supplier',
        phone: '555-0200',
        address: 'Audit address',
        notes: '',
      ),
    );
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
      home: PurchasesPage(store: store),
    ));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final tr = AppLocalizations.of(tester.element(find.byType(PurchasesPage)));
    await tester.tap(find.text(tr.text('new_purchase')).first);
    await tester.pumpAndSettle();
    final supplierField = find.byWidgetPredicate(
      (widget) =>
          widget is DropdownButtonFormField<String> &&
          widget.decoration.labelText == tr.text('supplier'),
    );
    await tester.tap(supplierField.last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('W02 supplier').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text(tr.text('search_product')).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('W02 fixture product').last);
    await tester.pumpAndSettle();
    final quantity = find.byWidgetPredicate(
      (widget) =>
          widget is TextFormField &&
          widget.decoration?.labelText == tr.text('quantity'),
    ).last;
    final cost = find.byWidgetPredicate(
      (widget) =>
          widget is TextFormField &&
          widget.decoration?.labelText == tr.text('unit_cost'),
    ).last;
    await tester.enterText(quantity, '2');
    await tester.enterText(cost, '6');
    await tester.tap(find.text(tr.text('add_product_to_purchase')).last);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip(tr.text('edit')).last);
    await tester.pumpAndSettle();
    final editQuantity = find.byWidgetPredicate(
      (widget) =>
          widget is TextFormField &&
          widget.decoration?.labelText == tr.text('quantity'),
    ).last;
    final editCost = find.byWidgetPredicate(
      (widget) =>
          widget is TextFormField &&
          widget.decoration?.labelText == tr.text('unit_cost'),
    ).last;
    await tester.enterText(editQuantity, '3');
    await tester.enterText(editCost, '7');
    await tester.tap(find.text(tr.text('save')).last);
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.delete_outline).last);
    await tester.pumpAndSettle();
    expect(find.text('W02 fixture product'), findsNothing);
    expect(await _rowCount('purchases', '1 = 1', const []), 0);

    await tester.pumpWidget(const SizedBox.shrink());
    final reopened = await _restartW02StoreFromExistingSqlite();
    addTearDown(() async {
      await reopened.runtime.prepareForShutdown();
      reopened.dispose();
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
      home: PurchasesPage(store: reopened),
    ));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final reopenedTr =
        AppLocalizations.of(tester.element(find.byType(PurchasesPage)));
    expect(find.text(reopenedTr.text('no_purchases_yet')), findsOneWidget);
    expect(await _rowCount('purchases', '1 = 1', const []), 0);
    expect(await _rowCount('purchase_items', '1 = 1', const []), 0);
    expect(await reopened.inventory.totalStockFromSqlite(_productId), 0);
  });

  // AUD-T01C-W02-120.
  testWidgets('cleared workstation cart remains empty after AppStore restart',
      (tester) async {
    final store = await _readyStore();
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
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
    await tester.tap(find.text('W02 fixture product').first);
    await tester.pumpAndSettle();
    final fields = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(TextField),
    );
    await tester.enterText(fields.at(0), '3');
    await tester.enterText(fields.at(1), '6');
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byIcon(Icons.add),
      ),
    );
    await tester.pumpAndSettle();
    final clearLabel = AppLocalizations.of(
      tester.element(find.byType(PurchaseWorkstationPage)),
    ).text('clear_cart');
    await tester.tap(find.byTooltip(clearLabel));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, clearLabel));
    await tester.pumpAndSettle();
    expect(find.text('W02 fixture product'), findsOneWidget);
    expect(await _rowCount('purchases', '1 = 1', const []), 0);

    await tester.pumpWidget(const SizedBox.shrink());
    final reopened = await _restartW02StoreFromExistingSqlite();
    addTearDown(() async {
      await reopened.runtime.prepareForShutdown();
      reopened.dispose();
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
      home: PurchaseWorkstationPage(store: reopened),
    ));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.text('W02 fixture product'), findsOneWidget);
    expect(await _rowCount('purchases', '1 = 1', const []), 0);
    expect(await reopened.inventory.totalStockFromSqlite(_productId), 0);
  });

  // AUD-T01C-W02-121.
  testWidgets('cash page purchase return refund survives AppStore restart',
      (tester) async {
    final store = await _readyStore();
    await _openW02RefundDrawer(store);
    final source = await store.commerce.createPurchase(
      supplierId: _supplierId,
      supplierName: 'W02 supplier',
      items: _twoUnits,
      receiveNow: true,
      paymentStatus: 'partial',
      paymentMethod: 'Cash',
      paidAmount: 6,
    );
    expect(
      await store.security.authorizeSensitiveAction(
        action: SensitiveAction.purchaseReverse,
        password: 'OwnerPass123',
      ),
      isTrue,
    );
    final returned = await store.commerce.createPurchaseReturn(
      sourcePurchaseId: source.id,
      items: <PurchaseItem>[
        PurchaseItem(
          sourceLineId: source.items.single.lineId,
          productId: _productId,
          productName: 'W02 fixture product',
          quantity: 1,
          unitCost: 6,
        ),
      ],
      reason: 'W02 cash page restart fixture',
    );
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
      home: CashPage(store: store),
    ));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await tester.tap(find.widgetWithText(OutlinedButton, 'Purchase return refund'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Post refund'));
    await tester.pumpAndSettle();
    expect(
      await _rowCount(
        'cash_ledger_transactions',
        "reference_id = ? AND type = 'supplier_refund' AND direction = 'in'",
        <Object>[returned.id],
      ),
      1,
    );

    await tester.pumpWidget(const SizedBox.shrink());
    final reopened = await _restartW02StoreFromExistingSqlite();
    addTearDown(() async {
      await reopened.runtime.prepareForShutdown();
      reopened.dispose();
    });
    expect(
      await _rowCount(
        'cash_ledger_transactions',
        "reference_id = ? AND type = 'supplier_refund' AND direction = 'in'",
        <Object>[returned.id],
      ),
      1,
    );
  });

  test('ordinary cash refund persists after reopening a cancelled purchase',
      () async {
    final original = await _readyStore();
    await _openW02RefundDrawer(original);
    final purchase = await original.commerce.createPurchase(
      supplierId: _supplierId,
      supplierName: 'W02 supplier',
      items: _twoUnits,
      receiveNow: true,
      paymentStatus: 'partial',
      paymentMethod: 'Cash',
      paidAmount: 6,
    );
    expect(
      await original.security.authorizeSensitiveAction(
        action: SensitiveAction.purchaseReverse,
        password: 'OwnerPass123',
      ),
      isTrue,
    );
    await original.commerce.cancelPurchase(
      purchase.id,
      reason: 'Isolated ordinary cash refund fixture',
    );
    const refundKey = 'w02-ordinary-refund-restart';
    expect(
      await original.commerce.refundPurchaseCash(
        purchaseId: purchase.id,
        amount: 6,
        idempotencyKey: refundKey,
      ),
      6,
    );

    final reopened = await _restartW02StoreFromExistingSqlite();
    addTearDown(() async {
      await reopened.runtime.prepareForShutdown();
      reopened.dispose();
    });
    final persisted = await reopened.commerce.reloadPurchaseFromSqlite(purchase.id);
    expect(persisted!.isCancelled, isTrue);
    final refundRow = await SqliteMigrationManager.database!.customSelect(
      "SELECT amount, direction, reference_type FROM cash_ledger_transactions "
      "WHERE idempotency_key = ? AND type = 'supplier_refund' AND deleted_at = ''",
      variables: <Variable<Object>>[
        Variable<String>('purchase_refund:${purchase.id}:$refundKey'),
      ],
    ).getSingle();
    expect(refundRow.read<double>('amount'), 6);
    expect(refundRow.read<String>('direction'), 'in');
    expect(refundRow.read<String>('reference_type'), 'purchase_refund');
  });

  // AUD-T01C-W02-123.
  testWidgets('workstation cart clear requires purchase management grant',
      (tester) async {
    final store = await _readyStore();
    expect(
      await store.security.authorizeSensitiveAction(
        action: SensitiveAction.rolesManage,
        password: 'OwnerPass123',
      ),
      isTrue,
    );
    await store.security.addOrUpdateRole(
      const UserRole(
        id: 'audit-w02-workstation-view-role',
        name: 'W02 workstation view only',
        permissions: <String>{AppPermission.purchasesView},
      ),
    );
    expect(
      await store.security.authorizeSensitiveAction(
        action: SensitiveAction.usersManage,
        password: 'OwnerPass123',
      ),
      isTrue,
    );
    await store.security.addOrUpdateUser(
      const AppUser(
        id: 'audit-w02-workstation-viewer',
        fullName: 'W02 workstation viewer',
        username: 'audit_w02_workstation_viewer',
        passwordHash: '',
        roleId: 'audit-w02-workstation-view-role',
      ),
      password: 'AuditW02Work123',
    );
    expect(
      await store.security.login(
          'audit_w02_workstation_viewer', 'AuditW02Work123'),
      isTrue,
    );
    expect(store.security.canManagePurchases, isFalse);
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
    final clearLabel = AppLocalizations.of(
      tester.element(find.byType(PurchaseWorkstationPage)),
    ).text('clear_cart');
    final clearButton = find.byTooltip(clearLabel);
    expect(clearButton, findsOneWidget);
    expect(tester.widget<IconButton>(clearButton).onPressed, isNull);
    expect(await _rowCount('purchases', '1 = 1', const []), 0);
    expect(await store.inventory.totalStockFromSqlite(_productId), 0);
  });

  // AUD-T01C-W02-075.
  testWidgets('purchase history denies a user without view permission',
      (tester) async {
    final store = await _readyStore();
    await store.commerce.addOrUpdateSupplier(
      const Supplier(
        id: _supplierId,
        name: 'W02 supplier',
        phone: '555-0200',
        address: 'Audit address',
        notes: '',
      ),
    );
    final purchase = await _draft(store);
    expect(
      await store.security.authorizeSensitiveAction(
        action: SensitiveAction.rolesManage,
        password: 'OwnerPass123',
      ),
      isTrue,
    );
    await store.security.addOrUpdateRole(
      const UserRole(
        id: 'audit-w02-no-purchase-view-role',
        name: 'W02 no purchase view',
        permissions: <String>{},
      ),
    );
    expect(
      await store.security.authorizeSensitiveAction(
        action: SensitiveAction.usersManage,
        password: 'OwnerPass123',
      ),
      isTrue,
    );
    await store.security.addOrUpdateUser(
      const AppUser(
        id: 'audit-w02-no-purchase-view-user',
        fullName: 'W02 no purchase viewer',
        username: 'audit_w02_no_purchase_view',
        passwordHash: '',
        roleId: 'audit-w02-no-purchase-view-role',
      ),
      password: 'AuditW02NoView123',
    );
    expect(
      await store.security.login(
          'audit_w02_no_purchase_view', 'AuditW02NoView123'),
      isTrue,
    );
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
      home: PurchasesPage(store: store),
    ));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final tr = AppLocalizations.of(tester.element(find.byType(PurchasesPage)));
    expect(find.text(tr.text('no_access_purchase_records')), findsOneWidget);
    expect(find.textContaining(purchase.purchaseNo), findsNothing);
  });

  // AUD-T01C-W02-076.
  testWidgets('empty purchase history handles a missing result set',
      (tester) async {
    final store = await _readyStore();
    await store.commerce.addOrUpdateSupplier(
      const Supplier(
        id: _supplierId,
        name: 'W02 supplier',
        phone: '555-0200',
        address: 'Audit address',
        notes: '',
      ),
    );
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
      home: PurchasesPage(store: store),
    ));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final tr = AppLocalizations.of(tester.element(find.byType(PurchasesPage)));
    expect(find.text(tr.text('no_purchases_yet')), findsOneWidget);
    // AUD-T01C-W02-103: no template can be duplicated without a source.
    expect(find.text(tr.text('duplicate_purchase')), findsNothing);
    expect(await _rowCount('purchases', '1 = 1', const []), 0);
  });

  // AUD-T01C-W02-101 and AUD-T01C-W02-108 through AUD-T01C-W02-111.
  test('purchase PDF retries and overlapping builds leave business rows intact',
      () async {
    final store = await _readyStore();
    final purchase = await _draft(store);
    final profileA = store.runtime.profile.copyWith(name: 'W02 PDF profile A');
    final profileB = store.runtime.profile.copyWith(name: 'W02 PDF profile B');
    Future<int> digest(List<int> bytes) => Future<int>.value(
          bytes.fold<int>(0, (value, byte) => (value * 31 + byte) & 0x7fffffff),
        );

    final beforeRows = await _rowCount('purchases', '1 = 1', const []);
    final beforePurchase = await SqliteMigrationManager.database!.customSelect(
      'SELECT status, version, paid_amount, payment_status FROM purchases WHERE id = ?',
      variables: <Variable<Object>>[Variable<String>(purchase.id)],
    ).getSingle();
    final beforeItem = await SqliteMigrationManager.database!.customSelect(
      'SELECT quantity, unit_cost FROM purchase_items WHERE purchase_id = ?',
      variables: <Variable<Object>>[Variable<String>(purchase.id)],
    ).getSingle();
    final first = await PurchasePdfService.buildPurchasePdf(
      purchase: purchase,
      profile: profileA,
      locale: const Locale('en'),
    );
    final retry = await PurchasePdfService.buildPurchasePdf(
      purchase: purchase,
      profile: profileA,
      locale: const Locale('en'),
    );
    final concurrent = await Future.wait(<Future<List<int>>>[
      PurchasePdfService.buildPurchasePdf(
        purchase: purchase,
        profile: profileA,
        locale: const Locale('en'),
      ),
      PurchasePdfService.buildPurchasePdf(
        purchase: purchase,
        profile: profileB,
        locale: const Locale('en'),
      ),
    ]);

    for (final bytes in <List<int>>[first, retry, ...concurrent]) {
      expect(bytes.take(4).toList(), <int>[37, 80, 68, 70]);
      expect(bytes.length, greaterThan(1000));
    }
    expect(await digest(concurrent[0]), isNot(await digest(concurrent[1])));
    expect(await _rowCount('purchases', '1 = 1', const []), beforeRows);
    expect(await _rowCount('purchase_items', 'purchase_id = ?', <Object>[purchase.id]), 1);
    final afterPurchase = await SqliteMigrationManager.database!.customSelect(
      'SELECT status, version, paid_amount, payment_status FROM purchases WHERE id = ?',
      variables: <Variable<Object>>[Variable<String>(purchase.id)],
    ).getSingle();
    final afterItem = await SqliteMigrationManager.database!.customSelect(
      'SELECT quantity, unit_cost FROM purchase_items WHERE purchase_id = ?',
      variables: <Variable<Object>>[Variable<String>(purchase.id)],
    ).getSingle();
    expect(afterPurchase.read<String>('status'), beforePurchase.read<String>('status'));
    expect(afterPurchase.read<int>('version'), beforePurchase.read<int>('version'));
    expect(afterPurchase.read<double>('paid_amount'), beforePurchase.read<double>('paid_amount'));
    expect(afterPurchase.read<String>('payment_status'), beforePurchase.read<String>('payment_status'));
    expect(afterItem.read<double>('quantity'), beforeItem.read<double>('quantity'));
    expect(afterItem.read<double>('unit_cost'), beforeItem.read<double>('unit_cost'));
  });

  // AUD-T01C-W02-102.
  test('purchase PDF handles a source with no lines', () async {
    final store = await _readyStore();
    final emptyPurchase = Purchase(
      id: 'audit-w02-empty-pdf',
      purchaseNo: 'PO-W02-EMPTY',
      supplierId: 'audit-w02-no-supplier',
      supplierName: '',
      date: DateTime.utc(2026, 7, 4),
      status: 'Draft',
      items: const <PurchaseItem>[],
      paymentStatus: 'credit',
      paymentMethod: 'Credit',
    );
    final bytes = await PurchasePdfService.buildPurchasePdf(
      purchase: emptyPurchase,
      profile: store.runtime.profile,
      locale: const Locale('en'),
    );
    expect(bytes.take(4).toList(), <int>[37, 80, 68, 70]);
    expect(bytes.length, greaterThan(1000));
    expect(await _rowCount('purchases', 'id = ?', <Object>[emptyPurchase.id]), 0);
  });

  // AUD-T01C-W02-080 through AUD-T01C-W02-090.
  test('purchase writes survive closing and reopening the SQLite app store',
      () async {
    final original = await _readyStore();
    await original.commerce.addOrUpdateSupplier(
      const Supplier(
        id: _supplierId,
        name: 'W02 supplier',
        phone: '555-0200',
        address: 'Audit address',
        notes: '',
      ),
    );
    final draft = await _draft(original);
    final updatedDraft = await original.commerce.updatePurchaseDraft(
      purchaseId: draft.id,
      expectedVersion: draft.version,
      supplierId: _supplierId,
      supplierName: 'W02 supplier',
      items: const <PurchaseItem>[
        PurchaseItem(
          productId: _productId,
          productName: 'W02 fixture product',
          quantity: 3,
          unitCost: 7,
        ),
      ],
      paymentStatus: 'credit',
      paymentMethod: 'Credit',
    );
    final deletedDraft = await _draft(original);
    await original.commerce.deleteDraftPurchase(deletedDraft.id);

    final settledPurchase = await original.commerce.createPurchase(
      supplierId: _supplierId,
      supplierName: 'W02 supplier',
      items: _twoUnits,
      receiveNow: true,
      paymentStatus: 'credit',
      paymentMethod: 'Credit',
    );
    final settlement = await original.commerce.settlePurchasePayment(
      purchaseId: settledPurchase.id,
      amount: 3,
      paymentMethod: 'Bank transfer',
      idempotencyKey: 'w02-restart-settlement',
    );
    final editedReceived = await original.commerce.updatePurchaseDraft(
      purchaseId: settledPurchase.id,
      expectedVersion: settlement.version,
      supplierId: _supplierId,
      supplierName: 'W02 supplier',
      items: const <PurchaseItem>[
        PurchaseItem(
          productId: _productId,
          productName: 'W02 fixture product',
          quantity: 3,
          unitCost: 6,
        ),
      ],
      paymentStatus: 'partial',
      paymentMethod: 'Bank transfer',
    );
    expect(editedReceived.paidAmount, 3);
    expect(editedReceived.subtotal, 18);

    final returnSource = await original.commerce.createPurchase(
      supplierId: _supplierId,
      supplierName: 'W02 supplier',
      items: const <PurchaseItem>[
        PurchaseItem(
          productId: _productId,
          productName: 'W02 fixture product',
          quantity: 5,
          unitCost: 6,
        ),
      ],
      receiveNow: true,
      paymentStatus: 'credit',
      paymentMethod: 'Credit',
    );
    expect(
      await original.security.authorizeSensitiveAction(
        action: SensitiveAction.purchaseReverse,
        password: 'OwnerPass123',
      ),
      isTrue,
    );
    final createdReturn = await original.commerce.createPurchaseReturn(
      sourcePurchaseId: returnSource.id,
      items: <PurchaseItem>[
        PurchaseItem(
          sourceLineId: returnSource.items.single.lineId,
          productId: _productId,
          productName: 'W02 fixture product',
          quantity: 1,
          unitCost: 6,
        ),
      ],
      reason: 'W02 SQLite restart return',
    );
    expect(
      await original.security.authorizeSensitiveAction(
        action: SensitiveAction.purchaseReverse,
        password: 'OwnerPass123',
      ),
      isTrue,
    );
    final editedReturn = await original.commerce.editPurchaseReturn(
      purchaseId: createdReturn.id,
      expectedVersion: createdReturn.version,
      supplierId: _supplierId,
      supplierName: 'W02 supplier',
      items: <PurchaseItem>[
        PurchaseItem(
          lineId: createdReturn.items.single.lineId,
          sourceLineId: returnSource.items.single.lineId,
          productId: _productId,
          productName: 'W02 fixture product',
          quantity: 2,
          unitCost: 6,
        ),
      ],
    );

    final cancelledPurchase = await original.commerce.createPurchase(
      supplierId: _supplierId,
      supplierName: 'W02 supplier',
      items: <PurchaseItem>[
        const PurchaseItem(
          productId: _productId,
          productName: 'W02 fixture product',
          quantity: 1,
          unitCost: 6,
        ),
      ],
      receiveNow: true,
      paymentStatus: 'credit',
      paymentMethod: 'Credit',
    );
    expect(
      await original.security.authorizeSensitiveAction(
        action: SensitiveAction.purchaseReverse,
        password: 'OwnerPass123',
      ),
      isTrue,
    );
    await original.commerce.cancelPurchase(cancelledPurchase.id,
        reason: 'W02 SQLite restart cancellation');

    final fullReturnSource = await original.commerce.createPurchase(
      supplierId: _supplierId,
      supplierName: 'W02 supplier',
      items: _twoUnits,
      receiveNow: true,
      paymentStatus: 'credit',
      paymentMethod: 'Credit',
    );
    expect(
      await original.security.authorizeSensitiveAction(
        action: SensitiveAction.purchaseReverse,
        password: 'OwnerPass123',
      ),
      isTrue,
    );
    await original.commerce.returnPurchase(
      fullReturnSource.id,
      reason: 'W02 SQLite restart full return',
    );

    await _openW02RefundDrawer(original);
    final cashPurchase = await original.commerce.createPurchase(
      supplierId: _supplierId,
      supplierName: 'W02 supplier',
      items: _twoUnits,
      receiveNow: true,
      paymentStatus: 'partial',
      paymentMethod: 'Cash',
      paidAmount: 6,
    );
    expect(
      await original.security.authorizeSensitiveAction(
        action: SensitiveAction.purchaseReverse,
        password: 'OwnerPass123',
      ),
      isTrue,
    );
    final cashReturn = await original.commerce.createPurchaseReturn(
      sourcePurchaseId: cashPurchase.id,
      items: <PurchaseItem>[
        PurchaseItem(
          sourceLineId: cashPurchase.items.single.lineId,
          productId: _productId,
          productName: 'W02 fixture product',
          quantity: 1,
          unitCost: 6,
        ),
      ],
      reason: 'W02 cash return restart fixture',
    );
    final refund = await original.commerce.refundPurchaseReturnCash(
      purchaseReturnId: cashReturn.id,
      amount: 6,
      idempotencyKey: 'w02-restart-cash-refund',
    );
    expect(refund, 6);

    final reopened = await _restartW02StoreFromExistingSqlite();
    addTearDown(() async {
      await reopened.runtime.prepareForShutdown();
      reopened.dispose();
    });
    final restoredDraft = await reopened.commerce.reloadPurchaseFromSqlite(
      updatedDraft.id,
    );
    expect(restoredDraft!.items.single.quantity, 3);
    expect(restoredDraft.subtotal, 21);
    final restoredDeletedDraft =
        await reopened.commerce.reloadPurchaseFromSqlite(deletedDraft.id);
    expect(restoredDeletedDraft!.isDeleted, isTrue);
    final restoredSettlement =
        await reopened.commerce.reloadPurchaseFromSqlite(settlement.id);
    expect(restoredSettlement!.paidAmount, 3);
    final restoredReceivedEdit =
        await reopened.commerce.reloadPurchaseFromSqlite(editedReceived.id);
    expect(restoredReceivedEdit!.items.single.quantity, 3);
    expect(restoredReceivedEdit.isReceived, isTrue);
    expect(restoredReceivedEdit.paidAmount, 3);
    expect(restoredReceivedEdit.subtotal, 18);
    final restoredReceivedLine =
        await SqliteMigrationManager.database!.customSelect(
      'SELECT product_id, quantity, unit_cost FROM purchase_items '
      'WHERE purchase_id = ?',
      variables: <Variable<Object>>[Variable<String>(editedReceived.id)],
    ).getSingle();
    expect(restoredReceivedLine.read<String>('product_id'), _productId);
    expect(restoredReceivedLine.read<double>('quantity'), 3);
    expect(restoredReceivedLine.read<double>('unit_cost'), 6);
    final restoredReturn =
        await reopened.commerce.reloadPurchaseFromSqlite(editedReturn.id);
    expect(restoredReturn!.items.single.quantity, 2);
    final restoredCancelled =
        await reopened.commerce.reloadPurchaseFromSqlite(cancelledPurchase.id);
    expect(restoredCancelled!.status, 'Cancelled');
    final restoredFullReturn = await reopened.commerce.reloadPurchaseFromSqlite(
      fullReturnSource.id,
    );
    expect(restoredFullReturn!.isReturned, isTrue);
    final restoredCashRefund =
        await reopened.commerce.reloadPurchaseFromSqlite(cashReturn.id);
    expect(restoredCashRefund!.isPurchaseReturn, isTrue);
    expect(
      await _rowCount(
        'cash_ledger_transactions',
        "reference_id = ? AND type = 'supplier_refund' AND direction = 'in'",
        <Object>[cashReturn.id],
      ),
      1,
    );
  });

  // AUD-T01C-W02-061.
  test('replaying draft deletion preserves one durable delete event', () async {
    final store = await _readyStore();
    final draft = await _draft(store);
    await store.commerce.deleteDraftPurchase(draft.id);
    await store.commerce.deleteDraftPurchase(draft.id);

    final row = await SqliteMigrationManager.database!.customSelect(
      'SELECT is_deleted FROM purchases WHERE id = ?',
      variables: <Variable<Object>>[Variable<String>(draft.id)],
    ).getSingle();
    expect(row.read<bool>('is_deleted'), isTrue);
    final deleteEvents = await SqliteMigrationManager.database!.customSelect(
      "SELECT COUNT(*) AS total FROM sync_events WHERE entity_type = 'purchase' AND entity_id = ? AND operation = 'delete'",
      variables: <Variable<Object>>[Variable<String>(draft.id)],
    ).getSingle();
    expect(deleteEvents.read<int>('total'), 1);
    expect(await store.inventory.totalStockFromSqlite(_productId), 0);
  });

  // AUD-T01C-W02-096.
  test('concurrent draft deletions preserve a single deleted purchase row',
      () async {
    final store = await _readyStore();
    final draft = await _draft(store);
    await Future.wait<void>(<Future<void>>[
      store.commerce.deleteDraftPurchase(draft.id),
      store.commerce.deleteDraftPurchase(draft.id),
    ]);
    final row = await SqliteMigrationManager.database!.customSelect(
      'SELECT deleted_at FROM purchases WHERE id = ?',
      variables: <Variable<Object>>[Variable<String>(draft.id)],
    ).getSingle();
    expect(row.read<String>('deleted_at'), isNotEmpty);
    expect(await _rowCount('purchases', 'id = ?', <Object>[draft.id]), 1);
    expect(await store.inventory.totalStockFromSqlite(_productId), 0);
  });

  // AUD-T01C-W02-001 and AUD-T01C-W02-002.
  test('purchase draft rejects invalid line sets without writing a document',
      () async {
    final store = await _readyStore();
    final before = await _rowCount('purchases', '1 = 1', const []);

    await expectLater(
      store.commerce.createPurchase(
        supplierId: _supplierId,
        supplierName: 'W02 supplier',
        items: const <PurchaseItem>[],
        receiveNow: false,
      ),
      throwsArgumentError,
    );
    await expectLater(
      store.commerce.createPurchase(
        supplierId: _supplierId,
        supplierName: 'W02 supplier',
        items: const <PurchaseItem>[
          PurchaseItem(
            productId: 'not-in-catalog',
            productName: 'Missing',
            quantity: 1,
            unitCost: 6,
          ),
        ],
        receiveNow: false,
      ),
      throwsArgumentError,
    );

    expect(await _rowCount('purchases', '1 = 1', const []), before);
    expect(await store.inventory.totalStockFromSqlite(_productId), 0);
    expect(await _rowCount('journal_entries', '1 = 1', const []), 0);
  });

  // AUD-T01C-W02-024.
  test('created purchase draft has a durable purchase sync event', () async {
    final store = await _readyStore();
    final draft = await _draft(store);
    final events = await SqliteMigrationManager.database!.customSelect(
      "SELECT operation FROM sync_events WHERE entity_type = 'purchase' AND entity_id = ?",
      variables: <Variable<Object>>[Variable<String>(draft.id)],
    ).get();

    expect(events.map((event) => event.read<String>('operation')),
        contains('create'));
    expect(await store.inventory.totalStockFromSqlite(_productId), 0);
  });

  // AUD-T01C-W02-026.
  test('concurrent draft creation persists distinct unreceived purchases',
      () async {
    final store = await _readyStore();
    final created = await Future.wait(<Future<Purchase>>[
      _draft(store),
      _draft(store),
    ]);

    expect(created.map((purchase) => purchase.id).toSet(), hasLength(2));
    expect(created.map((purchase) => purchase.purchaseNo).toSet(), hasLength(2));
    expect(await _rowCount('purchases', 'status = ?', const ['Draft']), 2);
    expect(await store.inventory.totalStockFromSqlite(_productId), 0);
  });

  // AUD-T01C-W02-003, AUD-T01C-W02-014, AUD-T01C-W02-017,
  // AUD-T01C-W02-018, AUD-T01C-W02-021, AUD-T01C-W02-027,
  // AUD-T01C-W02-051,
  // and AUD-T01C-W02-045.
  test('purchase management permission is enforced before draft persistence',
      () async {
    final store = await _readyStore();
    final received = await store.commerce.createPurchase(
      supplierId: _supplierId,
      supplierName: 'W02 supplier',
      items: _twoUnits,
      receiveNow: true,
      paymentStatus: 'credit',
      paymentMethod: 'Credit',
    );
    final receivedForFullReturn = await store.commerce.createPurchase(
      supplierId: _supplierId,
      supplierName: 'W02 supplier',
      items: _twoUnits,
      receiveNow: true,
      paymentStatus: 'credit',
      paymentMethod: 'Credit',
    );
    expect(
      await store.security.authorizeSensitiveAction(
        action: SensitiveAction.purchaseReverse,
        password: 'OwnerPass123',
      ),
      isTrue,
    );
    final returnBeforeRestrictedLogin = await store.commerce.createPurchaseReturn(
      sourcePurchaseId: received.id,
      items: <PurchaseItem>[
        PurchaseItem(
          sourceLineId: received.items.single.lineId,
          productId: _productId,
          productName: 'W02 fixture product',
          quantity: 1,
          unitCost: 6,
        ),
      ],
    );
    expect(
      await store.security.authorizeSensitiveAction(
        action: SensitiveAction.rolesManage,
        password: 'OwnerPass123',
      ),
      isTrue,
    );
    final persistedDraft = await _draft(store);
    await store.security.addOrUpdateRole(
      const UserRole(
        id: 'audit-w02-read-only-role',
        name: 'W02 purchase read only',
        permissions: <String>{AppPermission.purchasesView},
      ),
    );
    expect(
      await store.security.authorizeSensitiveAction(
        action: SensitiveAction.usersManage,
        password: 'OwnerPass123',
      ),
      isTrue,
    );
    await store.security.addOrUpdateUser(
      const AppUser(
        id: 'audit-w02-reader',
        fullName: 'W02 reader',
        username: 'audit_w02_reader',
        passwordHash: '',
        roleId: 'audit-w02-read-only-role',
      ),
      password: 'AuditW02Read123',
    );
    expect(await store.security.login('audit_w02_reader', 'AuditW02Read123'),
        isTrue);

    await expectLater(_draft(store), throwsStateError);
    await expectLater(
      store.commerce.receivePurchase(persistedDraft.id),
      throwsStateError,
    );
    await expectLater(
      store.commerce.updatePurchaseDraft(
        purchaseId: persistedDraft.id,
        expectedVersion: persistedDraft.version,
        supplierId: _supplierId,
        supplierName: 'Denied edit',
        items: _twoUnits,
      ),
      throwsStateError,
    );
    await expectLater(
      store.commerce.deleteDraftPurchase(persistedDraft.id),
      throwsStateError,
    );
    await expectLater(
      store.commerce.cancelPurchase(received.id),
      throwsStateError,
    );
    await expectLater(
      store.commerce.returnPurchase(receivedForFullReturn.id),
      throwsStateError,
    );
    await expectLater(
      store.commerce.createPurchaseReturn(
        sourcePurchaseId: received.id,
        items: <PurchaseItem>[
          PurchaseItem(
            sourceLineId: received.items.single.lineId,
            productId: _productId,
            productName: 'W02 fixture product',
            quantity: 1,
            unitCost: 6,
          ),
        ],
      ),
      throwsStateError,
    );
    await expectLater(
      store.commerce.editPurchaseReturn(
        purchaseId: returnBeforeRestrictedLogin.id,
        expectedVersion: returnBeforeRestrictedLogin.version,
        supplierId: _supplierId,
        supplierName: 'W02 supplier',
        items: returnBeforeRestrictedLogin.items,
      ),
      throwsStateError,
    );
    Future<List<int>> settlementEvidence() async => <int>[
          await _rowCount(
            'payment_vouchers',
            'idempotency_key = ?',
            const ['audit-w02-denied-settlement'],
          ),
          await _rowCount(
            'payment_allocations',
            'voucher_id IN (SELECT id FROM payment_vouchers WHERE idempotency_key = ?)',
            const ['audit-w02-denied-settlement'],
          ),
          await _rowCount(
            'cash_ledger_transactions',
            'reference_id = ?',
            <Object>[received.id],
          ),
          await _rowCount(
            'journal_entries',
            'reference_id = ?',
            <Object>[received.id],
          ),
          await _rowCount(
            'account_transactions',
            "reference_id = ? AND transaction_type = 'payment'",
            <Object>[received.id],
          ),
        ];
    final financeBeforeDeniedSettlement = await settlementEvidence();
    await expectLater(
      store.commerce.settlePurchasePayment(
        purchaseId: received.id,
        amount: 1,
        paymentMethod: 'Bank transfer',
        idempotencyKey: 'audit-w02-denied-settlement',
      ),
      throwsStateError,
    );
    await expectLater(
      store.commerce.refundPurchaseReturnCash(
        purchaseReturnId: returnBeforeRestrictedLogin.id,
        amount: 6,
        idempotencyKey: 'audit-w02-denied-return-refund',
      ),
      throwsStateError,
    );
    expect(await settlementEvidence(), financeBeforeDeniedSettlement);
    expect(await _rowCount('purchases', '1 = 1', const []), 4);
    expect(await store.inventory.totalStockFromSqlite(_productId), 3);
  });

  // AUD-T01C-W02-006.
  test('concurrent purchase creation reserves unique identities and receipts',
      () async {
    final store = await _readyStore();
    final purchases = await Future.wait(<Future<Purchase>>[
      store.commerce.createPurchase(
        supplierId: _supplierId,
        supplierName: 'W02 supplier',
        items: _twoUnits,
        receiveNow: true,
        paymentStatus: 'credit',
        paymentMethod: 'Credit',
      ),
      store.commerce.createPurchase(
        supplierId: _supplierId,
        supplierName: 'W02 supplier',
        items: _twoUnits,
        receiveNow: true,
        paymentStatus: 'credit',
        paymentMethod: 'Credit',
      ),
    ]);

    expect(purchases.map((purchase) => purchase.id).toSet(), hasLength(2));
    expect(purchases.map((purchase) => purchase.purchaseNo).toSet(), hasLength(2));
    expect(await store.inventory.totalStockFromSqlite(_productId), 4);
    expect(
      await _rowCount(
        'journal_entries',
        "reference_type = 'purchase' AND status = 'posted' AND deleted_at = ''",
        const [],
      ),
      2,
    );
    expect(
      await _rowCount('purchase_items', 'product_id = ?', const [_productId]),
      2,
    );
  });

  // AUD-T01C-W02-004, AUD-T01C-W02-005, AUD-T01C-W02-029,
  // and AUD-T01C-W02-079.
  test('draft edit uses version compare and persists replacement line values',
      () async {
    final store = await _readyStore();
    final draft = await _draft(store);
    final updated = await store.commerce.updatePurchaseDraft(
      purchaseId: draft.id,
      expectedVersion: draft.version,
      supplierId: 'audit-w02-updated-supplier',
      supplierName: 'Updated supplier',
      items: const <PurchaseItem>[
        PurchaseItem(
          productId: _productId,
          productName: 'W02 fixture product',
          quantity: 3,
          unitCost: 7,
        ),
      ],
      paymentStatus: 'partial',
      paymentMethod: 'Bank transfer',
      paidAmount: 5,
    );

    expect(updated.version, draft.version + 1);
    expect(updated.supplierId, 'audit-w02-updated-supplier');
    expect(updated.subtotal, 21);
    expect(updated.paidAmount, 5);
    final persisted = await SqliteMigrationManager.database!.customSelect(
      'SELECT supplier_id, version, payment_status, paid_amount FROM purchases WHERE id = ?',
      variables: <Variable<Object>>[Variable<String>(draft.id)],
    ).getSingle();
    expect(persisted.read<String>('supplier_id'), 'audit-w02-updated-supplier');
    expect(persisted.read<int>('version'), draft.version + 1);
    expect(persisted.read<String>('payment_status'), 'partial');
    expect(persisted.read<double>('paid_amount'), 5);
    final lines = await SqliteMigrationManager.database!.customSelect(
      'SELECT quantity, unit_cost FROM purchase_items WHERE purchase_id = ?',
      variables: <Variable<Object>>[Variable<String>(draft.id)],
    ).get();
    expect(lines, hasLength(1));
    expect(lines.single.read<double>('quantity'), 3);
    expect(lines.single.read<double>('unit_cost'), 7);

    await expectLater(
      store.commerce.updatePurchaseDraft(
        purchaseId: draft.id,
        expectedVersion: draft.version,
        supplierId: 'audit-w02-updated-supplier',
        supplierName: 'Updated supplier',
        items: const <PurchaseItem>[
          PurchaseItem(
            productId: _productId,
            productName: 'W02 fixture product',
            quantity: 3,
            unitCost: 7,
          ),
        ],
        paymentStatus: 'partial',
        paymentMethod: 'Bank transfer',
        paidAmount: 5,
      ),
      throwsStateError,
    );
    expect(await _rowCount('purchase_items', 'purchase_id = ?', [draft.id]), 1);
    final afterReplay = await store.commerce.reloadPurchaseFromSqlite(draft.id);
    expect(afterReplay!.supplierId, 'audit-w02-updated-supplier');
    expect(afterReplay.items.single.quantity, 3);
    expect(afterReplay.items.single.unitCost, 7);
    expect(afterReplay.paidAmount, 5);
    final reverted = await store.commerce.updatePurchaseDraft(
      purchaseId: draft.id,
      expectedVersion: afterReplay.version,
      supplierId: _supplierId,
      supplierName: 'W02 supplier',
      items: _twoUnits,
      paymentStatus: 'paid',
      paymentMethod: 'Cash',
      paidAmount: 0,
    );
    expect(reverted.supplierId, _supplierId);
    expect(reverted.subtotal, 12);
    expect(reverted.items.single.quantity, 2);
    final editEvents = await SqliteMigrationManager.database!.customSelect(
      "SELECT COUNT(*) AS total FROM sync_events WHERE entity_type = 'purchase' AND entity_id = ? AND operation = 'update'",
      variables: <Variable<Object>>[Variable<String>(draft.id)],
    ).getSingle();
    expect(editEvents.read<int>('total'), greaterThanOrEqualTo(1));
  });

  // AUD-T01C-W02-050 and AUD-T01C-W02-077.
  test('concurrent draft editors cannot both commit the same version',
      () async {
    final store = await _readyStore();
    final draft = await _draft(store);

    Future<Object> attemptEdit({
      required String supplierId,
      required String supplierName,
      required double quantity,
      required double unitCost,
    }) async {
      try {
        return await store.commerce.updatePurchaseDraft(
          purchaseId: draft.id,
          expectedVersion: draft.version,
          supplierId: supplierId,
          supplierName: supplierName,
          items: <PurchaseItem>[
            PurchaseItem(
              productId: _productId,
              productName: 'W02 fixture product',
              quantity: quantity,
              unitCost: unitCost,
            ),
          ],
        );
      } catch (error) {
        return error;
      }
    }

    final outcomes = await Future.wait(<Future<Object>>[
      attemptEdit(
        supplierId: 'audit-w02-concurrent-a',
        supplierName: 'Concurrent A',
        quantity: 3,
        unitCost: 7,
      ),
      attemptEdit(
        supplierId: 'audit-w02-concurrent-b',
        supplierName: 'Concurrent B',
        quantity: 4,
        unitCost: 8,
      ),
    ]);

    expect(outcomes.whereType<Purchase>(), hasLength(1));
    expect(outcomes.whereType<StateError>(), hasLength(1));
    final persisted = await store.commerce.reloadPurchaseFromSqlite(draft.id);
    expect(persisted!.version, draft.version + 1);
    expect(
      <String>{'audit-w02-concurrent-a', 'audit-w02-concurrent-b'},
      contains(persisted.supplierId),
    );
    expect(await _rowCount('purchase_items', 'purchase_id = ?', [draft.id]), 1);
    expect(await store.inventory.totalStockFromSqlite(_productId), 0);
  });

  // AUD-T01C-W02-012, AUD-T01C-W02-015, and AUD-T01C-W02-016.
  test('deleting a received invoice is rejected without changing stock or row',
      () async {
    final store = await _readyStore();
    final purchase = await store.commerce.createPurchase(
      supplierId: _supplierId,
      supplierName: 'W02 supplier',
      items: _twoUnits,
      receiveNow: true,
      paymentStatus: 'credit',
      paymentMethod: 'Credit',
    );
    final db = SqliteMigrationManager.database!;
    final before = await db.customSelect(
      'SELECT status, deleted_at, version FROM purchases WHERE id = ?',
      variables: <Variable<Object>>[Variable<String>(purchase.id)],
    ).getSingle();

    await expectLater(
      store.commerce.deleteDraftPurchase(purchase.id),
      throwsStateError,
    );

    final after = await db.customSelect(
      'SELECT status, deleted_at, version FROM purchases WHERE id = ?',
      variables: <Variable<Object>>[Variable<String>(purchase.id)],
    ).getSingle();
    expect(after.read<String>('status'), before.read<String>('status'));
    expect(after.read<String>('deleted_at'), before.read<String>('deleted_at'));
    expect(after.read<int>('version'), before.read<int>('version'));
    expect(await store.inventory.totalStockFromSqlite(_productId), 2);
  });

  // AUD-T01C-W02-013.
  test('failed purchase cancellation rolls back ledger and physical reversal',
      () async {
    final store = await _readyStore();
    final purchase = await store.commerce.createPurchase(
      supplierId: _supplierId,
      supplierName: 'W02 supplier',
      items: _twoUnits,
      receiveNow: true,
      paymentStatus: 'credit',
      paymentMethod: 'Credit',
    );
    final db = SqliteMigrationManager.database!;
    final beforeStatus = await db.customSelect(
      'SELECT status, reversal_applied FROM purchases WHERE id = ?',
      variables: <Variable<Object>>[Variable<String>(purchase.id)],
    ).getSingle();
    final beforeJournalCount = await _rowCount(
      'journal_entries',
      "reference_id = ? AND status = 'posted' AND deleted_at = ''",
      <Object>[purchase.id],
    );
    await db.customStatement('''
      CREATE TEMP TRIGGER audit_w02_cancel_failure
      BEFORE INSERT ON journal_entries
      BEGIN SELECT RAISE(ABORT, 'W02 injected cancellation failure'); END
    ''');
    try {
      await expectLater(
        store.commerce.cancelPurchase(purchase.id, reason: 'injected failure'),
        throwsA(anything),
      );
    } finally {
      await db.customStatement(
        'DROP TRIGGER IF EXISTS audit_w02_cancel_failure',
      );
    }

    final afterStatus = await db.customSelect(
      'SELECT status, reversal_applied FROM purchases WHERE id = ?',
      variables: <Variable<Object>>[Variable<String>(purchase.id)],
    ).getSingle();
    expect(afterStatus.read<String>('status'), beforeStatus.read<String>('status'));
    expect(afterStatus.read<int>('reversal_applied'),
        beforeStatus.read<int>('reversal_applied'));
    expect(
      await _rowCount(
        'journal_entries',
        "reference_id = ? AND status = 'posted' AND deleted_at = ''",
        <Object>[purchase.id],
      ),
      beforeJournalCount,
    );
    expect(await store.inventory.totalStockFromSqlite(_productId), 2);
  });

  // AUD-T01C-W02-028.
  test('cancel rejects an unknown purchase without writing financial rows',
      () async {
    final store = await _readyStore();
    expect(
      await store.security.authorizeSensitiveAction(
        action: SensitiveAction.purchaseReverse,
        password: 'OwnerPass123',
      ),
      isTrue,
    );

    await expectLater(
      store.commerce.cancelPurchase('missing-w02-purchase'),
      throwsArgumentError,
    );
    expect(await _rowCount('purchases', '1 = 1', const []), 0);
    expect(await _rowCount('journal_entries', '1 = 1', const []), 0);
    expect(await store.inventory.totalStockFromSqlite(_productId), 0);
  });

  test('concurrent receipt of one draft posts its stock and journal once',
      () async {
    final store = await _readyStore();
    final draft = await _draft(store);

    await Future.wait(<Future<void>>[
      store.commerce.receivePurchase(draft.id),
      store.commerce.receivePurchase(draft.id),
    ]);

    final persisted = await store.commerce.reloadPurchaseFromSqlite(draft.id);
    expect(persisted, isNotNull);
    expect(persisted!.status, 'Received');
    expect(await store.inventory.totalStockFromSqlite(_productId), 2);
    expect(
      await _rowCount(
        'journal_entries',
        "reference_type = 'purchase' AND reference_id = ? AND status = 'posted' AND deleted_at = ''",
        <Object>[draft.id],
      ),
      1,
    );
    expect(
      await _rowCount(
        'stock_movements',
        "movement_type = 'purchase_receive' AND reference_id = ? AND deleted_at = ''",
        <Object>[draft.id],
      ),
      1,
    );
  });

  // AUD-T01C-W02-008, AUD-T01C-W02-031, and AUD-T01C-W02-055.
  test('received purchase cancellation reverses physical stock and is replay safe',
      () async {
    final store = await _readyStore();
    final purchase = await store.commerce.createPurchase(
      supplierId: _supplierId,
      supplierName: 'W02 supplier',
      items: _twoUnits,
      receiveNow: true,
      paymentStatus: 'credit',
      paymentMethod: 'Credit',
    );
    expect(await store.inventory.totalStockFromSqlite(_productId), 2);

    await store.commerce.cancelPurchase(
      purchase.id,
      reason: 'W02 cancellation replay fixture',
    );
    final afterCancel = await SqliteMigrationManager.database!.customSelect(
      'SELECT status, reversal_applied FROM purchases WHERE id = ?',
      variables: <Variable<Object>>[Variable<String>(purchase.id)],
    ).getSingle();
    final cancellationJournalCount = await _rowCount(
      'journal_entries',
      "reference_id = ? AND status = 'posted' AND deleted_at = ''",
      <Object>[purchase.id],
    );
    expect(afterCancel.read<String>('status'), 'Cancelled');
    expect(afterCancel.read<int>('reversal_applied'), 1);
    expect(await store.inventory.totalStockFromSqlite(_productId), 0);
    final supplierReversal = await SqliteMigrationManager.database!.customSelect(
      "SELECT debit, credit FROM account_transactions WHERE account_type = 'supplier' AND account_id = ? AND reference_id = ? AND transaction_type = 'cancel' AND deleted_at = ''",
      variables: <Variable<Object>>[
        Variable<String>(_supplierId),
        Variable<String>(purchase.id),
      ],
    ).get();
    expect(supplierReversal, hasLength(1));
    expect(supplierReversal.single.read<double>('debit'), 12);
    expect(supplierReversal.single.read<double>('credit'), 0);

    await store.commerce.cancelPurchase(
      purchase.id,
      reason: 'retry of same cancellation',
    );
    expect(await store.inventory.totalStockFromSqlite(_productId), 0);
    expect(
      await _rowCount(
        'journal_entries',
        "reference_id = ? AND status = 'posted' AND deleted_at = ''",
        <Object>[purchase.id],
      ),
      cancellationJournalCount,
    );
    final events = await SqliteMigrationManager.database!.customSelect(
      "SELECT operation FROM sync_events WHERE entity_type = 'purchase' AND entity_id = ? AND operation = 'return'",
      variables: <Variable<Object>>[Variable<String>(purchase.id)],
    ).get();
    expect(events.map((event) => event.read<String>('operation')),
        contains('cancel'));
  });

  // AUD-T01C-W02-064.
  test('concurrent cancellation reverses one purchase only once', () async {
    final store = await _readyStore();
    final purchase = await store.commerce.createPurchase(
      supplierId: _supplierId,
      supplierName: 'W02 supplier',
      items: _twoUnits,
      receiveNow: true,
      paymentStatus: 'credit',
      paymentMethod: 'Credit',
    );
    expect(
      await store.security.authorizeSensitiveAction(
        action: SensitiveAction.purchaseReverse,
        password: 'OwnerPass123',
      ),
      isTrue,
    );

    await Future.wait<void>(<Future<void>>[
      store.commerce.cancelPurchase(purchase.id, reason: 'concurrent cancel A'),
      store.commerce.cancelPurchase(purchase.id, reason: 'concurrent cancel B'),
    ]);

    expect(await store.inventory.totalStockFromSqlite(_productId), 0);
    expect(
      await _rowCount(
        'stock_movements',
        "reference_id = ? AND movement_type = 'purchase_cancel' AND deleted_at = ''",
        <Object>[purchase.id],
      ),
      1,
    );
    expect(
      await _rowCount(
        'journal_entries',
        "reference_id = ? AND status = 'posted' AND deleted_at = ''",
        <Object>[purchase.id],
      ),
      2,
    );
    final cancelled = await store.commerce.reloadPurchaseFromSqlite(purchase.id);
    expect(cancelled!.status, 'Cancelled');
    expect(cancelled.reversalApplied, isTrue);
  });

  // AUD-T01C-W02-046 through AUD-T01C-W02-048.
  test('purchase return rejects quantity beyond source without writes',
      () async {
    final store = await _readyStore();
    final source = await store.commerce.createPurchase(
      supplierId: _supplierId,
      supplierName: 'W02 supplier',
      items: _twoUnits,
      receiveNow: true,
      paymentStatus: 'credit',
      paymentMethod: 'Credit',
    );
    expect(
      await store.security.authorizeSensitiveAction(
        action: SensitiveAction.purchaseReverse,
        password: 'OwnerPass123',
      ),
      isTrue,
    );

    await expectLater(
      store.commerce.createPurchaseReturn(
        sourcePurchaseId: source.id,
        items: <PurchaseItem>[
          PurchaseItem(
            sourceLineId: source.items.single.lineId,
            productId: _productId,
            productName: 'W02 fixture product',
            quantity: 3,
            unitCost: 6,
          ),
        ],
        reason: 'W02 over-source return boundary',
      ),
      throwsA(isA<LocalizedDomainException>()),
    );
    expect(await _rowCount('purchases', "document_type = 'purchase_return'", const []), 0);
    expect(await store.inventory.totalStockFromSqlite(_productId), 2);
    final sourceOnDisk = await store.commerce.reloadPurchaseFromSqlite(source.id);
    expect(sourceOnDisk!.status, 'Received');
    expect(sourceOnDisk.items.single.quantity, 2);
  });

  test('full purchase return reverses payable, stock, and replay once',
      () async {
    final store = await _readyStore();
    final purchase = await store.commerce.createPurchase(
      supplierId: _supplierId,
      supplierName: 'W02 supplier',
      items: _twoUnits,
      receiveNow: true,
      paymentStatus: 'credit',
      paymentMethod: 'Credit',
    );
    expect(
      await store.security.authorizeSensitiveAction(
        action: SensitiveAction.purchaseReverse,
        password: 'OwnerPass123',
      ),
      isTrue,
    );
    await store.commerce.returnPurchase(
      purchase.id,
      reason: 'W02 full return replay fixture',
    );

    final returned = await store.commerce.reloadPurchaseFromSqlite(purchase.id);
    expect(returned!.status, 'Returned');
    expect(returned.reversalApplied, isTrue);
    expect(await store.inventory.totalStockFromSqlite(_productId), 0);
    final originalJournal = await SqliteMigrationManager.database!.customSelect(
      "SELECT id, status FROM journal_entries "
      "WHERE reference_type = 'purchase' AND reference_id = ? AND deleted_at = ''",
      variables: <Variable<Object>>[Variable<String>(purchase.id)],
    ).getSingle();
    expect(originalJournal.read<String>('status'), 'reversed');
    final reversalJournal = await SqliteMigrationManager.database!.customSelect(
      "SELECT id FROM journal_entries WHERE reversed_entry_id = ? "
      "AND status = 'posted' AND deleted_at = ''",
      variables: <Variable<Object>>[
        Variable<String>(originalJournal.read<String>('id')),
      ],
    ).getSingle();
    final originalJournalLines = await SqliteMigrationManager.database!.customSelect(
      'SELECT account_id, debit, credit FROM journal_lines '
      'WHERE entry_id = ? ORDER BY line_no',
      variables: <Variable<Object>>[
        Variable<String>(originalJournal.read<String>('id')),
      ],
    ).get();
    final reversalJournalLines = await SqliteMigrationManager.database!.customSelect(
      'SELECT account_id, debit, credit FROM journal_lines '
      'WHERE entry_id = ? ORDER BY line_no',
      variables: <Variable<Object>>[
        Variable<String>(reversalJournal.read<String>('id')),
      ],
    ).get();
    expect(reversalJournalLines, hasLength(originalJournalLines.length));
    for (var index = 0; index < originalJournalLines.length; index++) {
      expect(
        reversalJournalLines[index].read<String>('account_id'),
        originalJournalLines[index].read<String>('account_id'),
      );
      expect(
        reversalJournalLines[index].read<double>('debit'),
        originalJournalLines[index].read<double>('credit'),
      );
      expect(
        reversalJournalLines[index].read<double>('credit'),
        originalJournalLines[index].read<double>('debit'),
      );
    }
    final supplierRows = await SqliteMigrationManager.database!.customSelect(
      "SELECT debit, credit FROM account_transactions WHERE account_type = 'supplier' AND account_id = ? AND reference_id = ? AND transaction_type = 'purchaseReturn' AND deleted_at = ''",
      variables: <Variable<Object>>[
        Variable<String>(_supplierId),
        Variable<String>(purchase.id),
      ],
    ).get();
    expect(supplierRows, hasLength(1));
    expect(supplierRows.single.read<double>('debit'), 12);
    expect(supplierRows.single.read<double>('credit'), 0);

    expect(
      await store.security.authorizeSensitiveAction(
        action: SensitiveAction.purchaseReverse,
        password: 'OwnerPass123',
      ),
      isTrue,
    );
    await store.commerce.returnPurchase(
      purchase.id,
      reason: 'retry of same full return',
    );
    final afterReplay = await store.commerce.reloadPurchaseFromSqlite(purchase.id);
    expect(afterReplay!.status, 'Returned');
    expect(await store.inventory.totalStockFromSqlite(_productId), 0);
    expect(
      await _rowCount(
        'account_transactions',
        "account_type = 'supplier' AND account_id = ? AND reference_id = ? AND transaction_type = 'purchaseReturn' AND deleted_at = ''",
        <Object>[_supplierId, purchase.id],
      ),
      1,
    );
    final events = await SqliteMigrationManager.database!.customSelect(
      "SELECT operation FROM sync_events WHERE entity_type = 'purchase' AND entity_id = ?",
      variables: <Variable<Object>>[Variable<String>(purchase.id)],
    ).get();
    expect(events, hasLength(1));
    expect(events.map((event) => event.read<String>('operation')),
        contains('return'));
  });

  // AUD-T01C-W02-095.
  test('concurrent full returns reverse payable and stock once', () async {
    final store = await _readyStore();
    final purchase = await store.commerce.createPurchase(
      supplierId: _supplierId,
      supplierName: 'W02 supplier',
      items: _twoUnits,
      receiveNow: true,
      paymentStatus: 'credit',
      paymentMethod: 'Credit',
    );
    expect(
      await store.security.authorizeSensitiveAction(
        action: SensitiveAction.purchaseReverse,
        password: 'OwnerPass123',
      ),
      isTrue,
    );
    await Future.wait<void>(<Future<void>>[
      store.commerce.returnPurchase(purchase.id, reason: 'concurrent return A'),
      store.commerce.returnPurchase(purchase.id, reason: 'concurrent return B'),
    ]);
    final persisted = await store.commerce.reloadPurchaseFromSqlite(purchase.id);
    expect(persisted!.isReturned, isTrue);
    expect(await store.inventory.totalStockFromSqlite(_productId), 0);
    expect(
      await _rowCount(
        'account_transactions',
        "account_type = 'supplier' AND account_id = ? AND reference_id = ? AND transaction_type = 'purchaseReturn' AND deleted_at = ''",
        <Object>[_supplierId, purchase.id],
      ),
      1,
    );
  });

  // AUD-T01C-W02-025.
  test('partial purchase return reduces available units and preserves source',
      () async {
    final store = await _readyStore();
    final purchase = await store.commerce.createPurchase(
      supplierId: _supplierId,
      supplierName: 'W02 supplier',
      items: const <PurchaseItem>[
        PurchaseItem(
          productId: _productId,
          productName: 'W02 fixture product',
          quantity: 5,
          unitCost: 6,
        ),
      ],
      receiveNow: true,
      paymentStatus: 'credit',
      paymentMethod: 'Credit',
    );
    expect(
      await store.security.authorizeSensitiveAction(
        action: SensitiveAction.purchaseReverse,
        password: 'OwnerPass123',
      ),
      isTrue,
    );
    final sourceLine = purchase.items.single;
    final returned = await store.commerce.createPurchaseReturn(
      sourcePurchaseId: purchase.id,
      items: <PurchaseItem>[
        PurchaseItem(
          sourceLineId: sourceLine.lineId,
          productId: _productId,
          productName: sourceLine.productName,
          quantity: 2,
          unitCost: sourceLine.unitCost,
        ),
      ],
      reason: 'W02 partial supplier return',
    );

    expect(returned.isPurchaseReturn, isTrue);
    expect(returned.sourcePurchaseId, purchase.id);
    expect(returned.subtotal, 12);
    expect(await store.inventory.totalStockFromSqlite(_productId), 3);
    final sourceOnDisk = await store.commerce.reloadPurchaseFromSqlite(purchase.id);
    expect(sourceOnDisk!.status, 'Received');
    expect(sourceOnDisk.items.single.quantity, 5);
    final returnEvents = await SqliteMigrationManager.database!.customSelect(
      "SELECT operation FROM sync_events WHERE entity_type = 'purchase' AND entity_id = ?",
      variables: <Variable<Object>>[Variable<String>(returned.id)],
    ).get();
    expect(returnEvents.map((event) => event.read<String>('operation')),
        contains('create_return'));
  });

  test('concurrent partial returns cannot exceed source invoice quantity',
      () async {
    final store = await _readyStore();
    final source = await store.commerce.createPurchase(
      supplierId: _supplierId,
      supplierName: 'W02 supplier',
      items: const <PurchaseItem>[
        PurchaseItem(
          productId: _productId,
          productName: 'W02 fixture product',
          quantity: 5,
          unitCost: 6,
        ),
      ],
      receiveNow: true,
      paymentStatus: 'credit',
      paymentMethod: 'Credit',
    );
    expect(
      await store.security.authorizeSensitiveAction(
        action: SensitiveAction.purchaseReverse,
        password: 'OwnerPass123',
      ),
      isTrue,
    );
    Future<bool> returnThreeUnits() async {
      try {
        await store.commerce.createPurchaseReturn(
          sourcePurchaseId: source.id,
          items: <PurchaseItem>[
            PurchaseItem(
              sourceLineId: source.items.single.lineId,
              productId: _productId,
              productName: 'W02 fixture product',
              quantity: 3,
              unitCost: 6,
            ),
          ],
          reason: 'W02 concurrent partial return',
        );
        return true;
      } on LocalizedDomainException {
        return false;
      }
    }

    final outcomes = await Future.wait<bool>(<Future<bool>>[
      returnThreeUnits(),
      returnThreeUnits(),
    ]);
    expect(outcomes.where((accepted) => accepted), hasLength(1));
    expect(outcomes.where((accepted) => !accepted), hasLength(1));
    expect(
      await _rowCount('purchases', "document_type = 'purchase_return'", const []),
      1,
    );
    expect(await store.inventory.totalStockFromSqlite(_productId), 2);
    final sourceOnDisk = await store.commerce.reloadPurchaseFromSqlite(source.id);
    expect(sourceOnDisk!.status, 'Received');
    expect(sourceOnDisk.items.single.quantity, 5);
  });

  // AUD-T01C-W02-019, AUD-T01C-W02-020, AUD-T01C-W02-022,
  // AUD-T01C-W02-023, AUD-T01C-W02-030, AUD-T01C-W02-049,
  // and AUD-T01C-W02-063.
  test('editing a posted purchase return reposts its changed quantity',
      () async {
    final store = await _readyStore();
    final source = await store.commerce.createPurchase(
      supplierId: _supplierId,
      supplierName: 'W02 supplier',
      items: const <PurchaseItem>[
        PurchaseItem(
          productId: _productId,
          productName: 'W02 fixture product',
          quantity: 5,
          unitCost: 6,
        ),
      ],
      receiveNow: true,
      paymentStatus: 'credit',
      paymentMethod: 'Credit',
    );
    expect(
      await store.security.authorizeSensitiveAction(
        action: SensitiveAction.purchaseReverse,
        password: 'OwnerPass123',
      ),
      isTrue,
    );
    final sourceLine = source.items.single;
    final initialReturn = await store.commerce.createPurchaseReturn(
      sourcePurchaseId: source.id,
      items: <PurchaseItem>[
        PurchaseItem(
          sourceLineId: sourceLine.lineId,
          productId: _productId,
          productName: sourceLine.productName,
          quantity: 2,
          unitCost: sourceLine.unitCost,
        ),
      ],
      reason: 'W02 return edit fixture',
    );
    expect(await store.inventory.totalStockFromSqlite(_productId), 3);
    expect(
      await store.security.authorizeSensitiveAction(
        action: SensitiveAction.purchaseReverse,
        password: 'OwnerPass123',
      ),
      isTrue,
    );
    final edited = await store.commerce.editPurchaseReturn(
      purchaseId: initialReturn.id,
      expectedVersion: initialReturn.version,
      supplierId: _supplierId,
      supplierName: 'W02 supplier',
      items: <PurchaseItem>[
        PurchaseItem(
          lineId: initialReturn.items.single.lineId,
          sourceLineId: sourceLine.lineId,
          productId: _productId,
          productName: sourceLine.productName,
          quantity: 3,
          unitCost: sourceLine.unitCost,
        ),
      ],
    );

    expect(edited.version, initialReturn.version + 1);
    expect(edited.subtotal, 18);
    expect(edited.items.single.quantity, 3);
    expect(await store.inventory.totalStockFromSqlite(_productId), 2);
    final editedOnDisk =
        await store.commerce.reloadPurchaseFromSqlite(edited.id);
    expect(editedOnDisk!.items.single.quantity, 3);
    expect(editedOnDisk.subtotal, 18);
    expect(
      await store.security.authorizeSensitiveAction(
        action: SensitiveAction.purchaseReverse,
        password: 'OwnerPass123',
      ),
      isTrue,
    );
    await expectLater(
      store.commerce.editPurchaseReturn(
        purchaseId: edited.id,
        expectedVersion: edited.version,
        supplierId: _supplierId,
        supplierName: 'W02 supplier',
        items: const <PurchaseItem>[],
      ),
      throwsArgumentError,
    );
    final returnAfterRejectedEdit =
        await store.commerce.reloadPurchaseFromSqlite(edited.id);
    expect(returnAfterRejectedEdit!.items.single.quantity, 3);
    expect(returnAfterRejectedEdit.subtotal, 18);
    expect(await store.inventory.totalStockFromSqlite(_productId), 2);
    final returnEditEvents = await SqliteMigrationManager.database!.customSelect(
      "SELECT COUNT(*) AS total FROM sync_events WHERE entity_type = 'purchase' AND entity_id = ? AND operation = 'edit_return'",
      variables: <Variable<Object>>[Variable<String>(edited.id)],
    ).getSingle();
    expect(returnEditEvents.read<int>('total'), 1);
    expect(
      await store.security.authorizeSensitiveAction(
        action: SensitiveAction.purchaseReverse,
        password: 'OwnerPass123',
      ),
      isTrue,
    );
    await expectLater(
      store.commerce.editPurchaseReturn(
        purchaseId: edited.id,
        expectedVersion: initialReturn.version,
        supplierId: _supplierId,
        supplierName: 'W02 supplier',
        items: <PurchaseItem>[
          PurchaseItem(
            lineId: initialReturn.items.single.lineId,
            sourceLineId: sourceLine.lineId,
            productId: _productId,
            productName: sourceLine.productName,
            quantity: 3,
            unitCost: sourceLine.unitCost,
          ),
        ],
      ),
      throwsStateError,
    );
    final returnAfterReplay =
        await store.commerce.reloadPurchaseFromSqlite(edited.id);
    expect(returnAfterReplay!.items.single.quantity, 3);
    expect(await store.inventory.totalStockFromSqlite(_productId), 2);
    final sourceAfterEdit =
        await store.commerce.reloadPurchaseFromSqlite(source.id);
    expect(sourceAfterEdit!.items.single.quantity, 5);
  });

  // AUD-T01C-W02-065.
  test('concurrent posted return edits accept only the current version',
      () async {
    final store = await _readyStore();
    final source = await store.commerce.createPurchase(
      supplierId: _supplierId,
      supplierName: 'W02 supplier',
      items: const <PurchaseItem>[
        PurchaseItem(
          productId: _productId,
          productName: 'W02 fixture product',
          quantity: 5,
          unitCost: 6,
        ),
      ],
      receiveNow: true,
      paymentStatus: 'credit',
      paymentMethod: 'Credit',
    );
    final sourceLine = source.items.single;
    expect(
      await store.security.authorizeSensitiveAction(
        action: SensitiveAction.purchaseReverse,
        password: 'OwnerPass123',
      ),
      isTrue,
    );
    final returned = await store.commerce.createPurchaseReturn(
      sourcePurchaseId: source.id,
      items: <PurchaseItem>[
        PurchaseItem(
          sourceLineId: sourceLine.lineId,
          productId: _productId,
          productName: sourceLine.productName,
          quantity: 1,
          unitCost: sourceLine.unitCost,
        ),
      ],
      reason: 'W02 concurrent return edit',
    );
    final expectedVersion = returned.version;

    Future<bool> editAtVersion(double quantity) async {
      try {
        await store.commerce.editPurchaseReturn(
          purchaseId: returned.id,
          expectedVersion: expectedVersion,
          supplierId: _supplierId,
          supplierName: 'W02 supplier',
          items: <PurchaseItem>[
            PurchaseItem(
              lineId: returned.items.single.lineId,
              sourceLineId: sourceLine.lineId,
              productId: _productId,
              productName: sourceLine.productName,
              quantity: quantity,
              unitCost: sourceLine.unitCost,
            ),
          ],
        );
        return true;
      } on StateError {
        return false;
      }
    }

    final outcomes = await Future.wait<bool>(<Future<bool>>[
      editAtVersion(2),
      editAtVersion(3),
    ]);
    expect(outcomes.where((committed) => committed), hasLength(1));
    expect(outcomes.where((committed) => !committed), hasLength(1));
    final persisted = await store.commerce.reloadPurchaseFromSqlite(returned.id);
    expect(persisted!.version, expectedVersion + 1);
    expect(<double>{2, 3}, contains(persisted.items.single.quantity));
    expect(
      await store.inventory.totalStockFromSqlite(_productId),
      5 - persisted.items.single.quantity,
    );
  });

  // AUD-T01C-W02-009, AUD-T01C-W02-010, AUD-T01C-W02-078,
  // and AUD-T01C-W02-091.
  test('received purchase edit retains payment and blocks underfunded reduction',
      () async {
    final store = await _readyStore();
    final purchase = await store.commerce.createPurchase(
      supplierId: _supplierId,
      supplierName: 'W02 supplier',
      items: const <PurchaseItem>[
        PurchaseItem(
          productId: _productId,
          productName: 'W02 fixture product',
          quantity: 4,
          unitCost: 6,
        ),
      ],
      receiveNow: true,
      paymentStatus: 'partial',
      paymentMethod: 'Bank transfer',
      paidAmount: 10,
    );
    final changed = await store.commerce.updatePurchaseDraft(
      purchaseId: purchase.id,
      expectedVersion: purchase.version,
      supplierId: _supplierId,
      supplierName: 'W02 supplier',
      items: const <PurchaseItem>[
        PurchaseItem(
          productId: _productId,
          productName: 'W02 fixture product',
          quantity: 5,
          unitCost: 6,
        ),
      ],
    );
    expect(changed.isReceived, isTrue);
    expect(changed.paidAmount, 10);
    expect(changed.balanceDue, 20);
    expect(await store.inventory.totalStockFromSqlite(_productId), 5);
    await expectLater(
      store.commerce.updatePurchaseDraft(
        purchaseId: purchase.id,
        expectedVersion: purchase.version,
        supplierId: _supplierId,
        supplierName: 'W02 supplier',
        items: const <PurchaseItem>[
          PurchaseItem(
            productId: _productId,
            productName: 'W02 fixture product',
            quantity: 5,
            unitCost: 6,
          ),
        ],
      ),
      throwsStateError,
    );
    final afterReplay = await store.commerce.reloadPurchaseFromSqlite(purchase.id);
    expect(afterReplay!.version, changed.version);
    expect(afterReplay.items.single.quantity, 5);
    expect(await store.inventory.totalStockFromSqlite(_productId), 5);

    await expectLater(
      store.commerce.updatePurchaseDraft(
        purchaseId: purchase.id,
        expectedVersion: changed.version,
        supplierId: _supplierId,
        supplierName: 'W02 supplier',
        items: const <PurchaseItem>[
          PurchaseItem(
            productId: _productId,
            productName: 'W02 fixture product',
            quantity: 1,
            unitCost: 6,
          ),
        ],
      ),
      throwsStateError,
    );
    final persisted = await store.commerce.reloadPurchaseFromSqlite(purchase.id);
    expect(persisted!.items.single.quantity, 5);
    expect(persisted.paidAmount, 10);
    expect(await store.inventory.totalStockFromSqlite(_productId), 5);
    final restoredQuantity = await store.commerce.updatePurchaseDraft(
      purchaseId: purchase.id,
      expectedVersion: persisted.version,
      supplierId: _supplierId,
      supplierName: 'W02 supplier',
      items: const <PurchaseItem>[
        PurchaseItem(
          productId: _productId,
          productName: 'W02 fixture product',
          quantity: 4,
          unitCost: 6,
        ),
      ],
      paymentStatus: 'partial',
      paymentMethod: 'Bank transfer',
    );
    expect(restoredQuantity.items.single.quantity, 4);
    expect(restoredQuantity.paidAmount, 10);
    expect(restoredQuantity.balanceDue, 14);
    expect(await store.inventory.totalStockFromSqlite(_productId), 4);
    final restoredOnDisk = await SqliteMigrationManager.database!.customSelect(
      'SELECT id, status, version, paid_amount FROM purchases WHERE id = ?',
      variables: <Variable<Object>>[Variable<String>(purchase.id)],
    ).getSingle();
    final restoredLineOnDisk =
        await SqliteMigrationManager.database!.customSelect(
      'SELECT quantity, unit_cost FROM purchase_items WHERE purchase_id = ?',
      variables: <Variable<Object>>[Variable<String>(purchase.id)],
    ).getSingle();
    final editHistory = await SqliteMigrationManager.database!.customSelect(
      "SELECT COUNT(*) AS n FROM sync_events "
      "WHERE entity_type = 'purchase' AND entity_id = ? "
      "AND operation = 'edit_repost'",
      variables: <Variable<Object>>[Variable<String>(purchase.id)],
    ).getSingle();
    expect(restoredOnDisk.read<String>('id'), purchase.id);
    expect(restoredOnDisk.read<String>('status'), 'Received');
    expect(restoredOnDisk.read<int>('version'), restoredQuantity.version);
    expect(restoredOnDisk.read<double>('paid_amount'), 10);
    expect(restoredLineOnDisk.read<double>('quantity'), 4);
    expect(restoredLineOnDisk.read<double>('unit_cost'), 6);
    expect(editHistory.read<int>('n'), 2);
  });

  // AUD-T01C-W02-094.
  test('concurrent received purchase edits accept one versioned replacement',
      () async {
    final store = await _readyStore();
    final purchase = await store.commerce.createPurchase(
      supplierId: _supplierId,
      supplierName: 'W02 supplier',
      items: const <PurchaseItem>[
        PurchaseItem(
          productId: _productId,
          productName: 'W02 fixture product',
          quantity: 4,
          unitCost: 6,
        ),
      ],
      receiveNow: true,
      paymentStatus: 'credit',
      paymentMethod: 'Credit',
    );
    Future<Object> edit(double quantity) async {
      try {
        return await store.commerce.updatePurchaseDraft(
          purchaseId: purchase.id,
          expectedVersion: purchase.version,
          supplierId: _supplierId,
          supplierName: 'W02 supplier',
          items: <PurchaseItem>[
            PurchaseItem(
              productId: _productId,
              productName: 'W02 fixture product',
              quantity: quantity,
              unitCost: 6,
            ),
          ],
          paymentStatus: 'credit',
          paymentMethod: 'Credit',
        );
      } catch (error) {
        return error;
      }
    }

    final outcomes = await Future.wait<Object>(<Future<Object>>[
      edit(5),
      edit(6),
    ]);
    expect(outcomes.whereType<Purchase>(), hasLength(1));
    expect(outcomes.whereType<StateError>(), hasLength(1));
    final persisted = await store.commerce.reloadPurchaseFromSqlite(purchase.id);
    expect(persisted!.version, purchase.version + 1);
    expect(<double>{5, 6}, contains(persisted.items.single.quantity));
    expect(
      await store.inventory.totalStockFromSqlite(_productId),
      persisted.items.single.quantity,
    );
  });

  // AUD-T01C-W02-058.
  test('purchase settlement replay with same key posts only one supplier payment',
      () async {
    final store = await _readyStore();
    final purchase = await store.commerce.createPurchase(
      supplierId: _supplierId,
      supplierName: 'W02 supplier',
      items: _twoUnits,
      receiveNow: true,
      paymentStatus: 'credit',
      paymentMethod: 'Credit',
    );
    const key = 'audit-w02-payment-replay';
    final first = await store.commerce.settlePurchasePayment(
      purchaseId: purchase.id,
      amount: 5,
      paymentMethod: 'Bank transfer',
      idempotencyKey: key,
      date: DateTime.utc(2026, 7, 4),
    );
    final replay = await store.commerce.settlePurchasePayment(
      purchaseId: purchase.id,
      amount: 5,
      paymentMethod: 'Bank transfer',
      idempotencyKey: key,
      date: DateTime.utc(2026, 7, 4),
    );

    expect(first.paidAmount, 5);
    expect(first.balanceDue, 7);
    expect(replay.paidAmount, 5);
    expect(replay.balanceDue, 7);
    expect(await _rowCount('payment_vouchers', 'idempotency_key = ?', const [key]), 1);
    expect(
      await _rowCount(
        'payment_allocations',
        "reference_type = 'purchase' AND reference_id = ? AND status = 'active' AND deleted_at = ''",
        <Object>[purchase.id],
      ),
      1,
    );
    final syncRows = await SqliteMigrationManager.database!.customSelect(
      "SELECT operation FROM sync_events WHERE entity_type = 'purchase' AND entity_id = ? AND operation = 'payment_cache_update'",
      variables: <Variable<Object>>[Variable<String>(purchase.id)],
    ).get();
    expect(syncRows, isNotEmpty);
  });

  // AUD-T01C-W02-066.
  test('concurrent supplier settlements cannot exceed invoice balance',
      () async {
    final store = await _readyStore();
    final purchase = await store.commerce.createPurchase(
      supplierId: _supplierId,
      supplierName: 'W02 supplier',
      items: _twoUnits,
      receiveNow: true,
      paymentStatus: 'credit',
      paymentMethod: 'Credit',
    );
    Future<bool> settle(String key) async {
      try {
        await store.commerce.settlePurchasePayment(
          purchaseId: purchase.id,
          amount: 8,
          paymentMethod: 'Bank transfer',
          idempotencyKey: key,
        );
        return true;
      } on StateError {
        return false;
      }
    }

    final outcomes = await Future.wait<bool>(<Future<bool>>[
      settle('w02-concurrent-payment-a'),
      settle('w02-concurrent-payment-b'),
    ]);
    expect(outcomes.where((accepted) => accepted), hasLength(1));
    expect(outcomes.where((accepted) => !accepted), hasLength(1));
    final persisted = await store.commerce.reloadPurchaseFromSqlite(purchase.id);
    expect(persisted!.paidAmount, 8);
    expect(persisted.balanceDue, 4);
    expect(
      await _rowCount(
        'payment_vouchers',
        "voucher_type = 'payment' AND deleted_at = ''",
        const <Object>[],
      ),
      1,
    );
  });

  // AUD-T01C-W02-044.
  test('purchase invoice print service returns a PDF document', () async {
    final store = await _readyStore();
    final purchase = await _draft(store);

    final bytes = await PurchasePdfService.buildPurchasePdf(
      purchase: purchase,
      profile: store.runtime.profile,
      locale: const Locale('en'),
    );

    expect(bytes.length, greaterThan(1000));
    expect(bytes.take(4).toList(), <int>[37, 80, 68, 70]);
    expect(purchase.items.single.productName, 'W02 fixture product');
    expect(purchase.subtotal, 12);
  });

  // AUD-T01C-W02-054.
  test('purchase return cash refund settles the supplier refund entitlement',
      () async {
    final store = await _readyStore();
    await _openW02RefundDrawer(store);
    final purchase = await store.commerce.createPurchase(
      supplierId: _supplierId,
      supplierName: 'W02 supplier',
      items: _twoUnits,
      receiveNow: true,
      paymentStatus: 'credit',
      paymentMethod: 'Credit',
    );
    expect(
      await store.security.authorizeSensitiveAction(
        action: SensitiveAction.purchaseReverse,
        password: 'OwnerPass123',
      ),
      isTrue,
    );
    final returned = await store.commerce.createPurchaseReturn(
      sourcePurchaseId: purchase.id,
      items: <PurchaseItem>[
        PurchaseItem(
          sourceLineId: purchase.items.single.lineId,
          productId: _productId,
          productName: 'W02 fixture product',
          quantity: 1,
          unitCost: 6,
        ),
      ],
      reason: 'W02 cash refund fixture',
    );
    expect(await store.commerce.refundablePurchaseReturnCashAmount(returned.id),
        6);

    final first = await store.commerce.refundPurchaseReturnCash(
      purchaseReturnId: returned.id,
      amount: 6,
      idempotencyKey: 'audit-w02-return-refund',
      date: DateTime.utc(2026, 7, 4),
    );
    final replay = await store.commerce.refundPurchaseReturnCash(
      purchaseReturnId: returned.id,
      amount: 6,
      idempotencyKey: 'audit-w02-return-refund',
      date: DateTime.utc(2026, 7, 4),
    );

    expect(first, 6);
    expect(replay, 6);
    final cashRows = await SqliteMigrationManager.database!.customSelect(
      '''
      SELECT amount, sync_status FROM cash_ledger_transactions
      WHERE type = 'supplier_refund' AND direction = 'in'
        AND reference_type = 'purchase_return_refund'
        AND reference_id LIKE ? AND reversal_of_id = '' AND deleted_at = ''
      ''',
      variables: <Variable<Object>>[
        Variable<String>('${returned.id}:%'),
      ],
    ).get();
    expect(cashRows, hasLength(1));
    expect(cashRows.single.read<double>('amount'), 6);
    expect(cashRows.single.read<String>('sync_status'), 'pending');
    expect(
      await _rowCount(
        'journal_entries',
        "reference_type = 'purchase_return_refund' AND reference_id LIKE ? AND status = 'posted' AND deleted_at = ''",
        <Object>['${returned.id}:%'],
      ),
      1,
    );
  });

  test('zero ordinary purchase cash refund is rejected without durable effects',
      () async {
    final store = await _readyStore();
    await _openW02RefundDrawer(store);
    final purchase = await store.commerce.createPurchase(
      supplierId: _supplierId,
      supplierName: 'W02 supplier',
      items: _twoUnits,
      receiveNow: true,
      paymentStatus: 'partial',
      paymentMethod: 'Cash',
      paidAmount: 6,
    );
    expect(
      await store.security.authorizeSensitiveAction(
        action: SensitiveAction.purchaseReverse,
        password: 'OwnerPass123',
      ),
      isTrue,
    );
    await store.commerce.cancelPurchase(
      purchase.id,
      reason: 'Zero refund boundary fixture',
    );

    const key = 'w02-zero-purchase-refund-boundary';
    await expectLater(
      store.commerce.refundPurchaseCash(
        purchaseId: purchase.id,
        amount: 0,
        idempotencyKey: key,
      ),
      throwsArgumentError,
    );

    final db = SqliteMigrationManager.database!;
    final refundRows = await db.customSelect(
      'SELECT COUNT(*) AS row_count FROM cash_ledger_transactions '
      'WHERE idempotency_key = ? AND deleted_at = ?',
      variables: <Variable<Object>>[
        Variable<String>('purchase_refund:${purchase.id}:$key'),
        const Variable<String>(''),
      ],
    ).getSingle();
    final refundJournals = await db.customSelect(
      'SELECT COUNT(*) AS row_count FROM journal_entries '
      'WHERE reference_type = ? AND reference_id = ? AND deleted_at = ?',
      variables: <Variable<Object>>[
        const Variable<String>('purchase_refund'),
        Variable<String>('${purchase.id}:$key'),
        const Variable<String>(''),
      ],
    ).getSingle();
    final persisted = await store.commerce.reloadPurchaseFromSqlite(purchase.id);
    expect(refundRows.read<int>('row_count'), 0);
    expect(refundJournals.read<int>('row_count'), 0);
    expect(persisted!.isCancelled, isTrue);
  });

  testWidgets(
      'restricted purchase actor cannot open draft line controls',
      (tester) async {
    final store = await _readyStore();
    await store.security.addOrUpdateRole(
      const UserRole(
        id: 'audit-w02-line-read-only-role',
        name: 'W02 line read only',
        permissions: <String>{AppPermission.purchasesView},
      ),
    );
    await store.security.addOrUpdateUser(
      const AppUser(
        id: 'audit-w02-line-reader',
        fullName: 'W02 line reader',
        username: 'audit_w02_line_reader',
        passwordHash: '',
        roleId: 'audit-w02-line-read-only-role',
      ),
      password: 'AuditW02LineRead123',
    );
    expect(
      await store.security.login(
        'audit_w02_line_reader',
        'AuditW02LineRead123',
      ),
      isTrue,
    );
    expect(store.security.canManagePurchases, isFalse);

    await tester.pumpWidget(MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
      home: PurchasesPage(store: store),
    ));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final tr = AppLocalizations.of(tester.element(find.byType(PurchasesPage)));
    final newPurchase = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, tr.text('new_purchase')),
    );
    expect(newPurchase.onPressed, isNull);
    expect(find.byIcon(Icons.delete_outline), findsNothing);
    expect(store.commerce.purchases, isEmpty);
  });
}
