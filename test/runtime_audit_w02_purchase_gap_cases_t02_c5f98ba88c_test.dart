// T02 targeted integration: 677e698fca7b0b6bc978ec09b6b2c47d9f52bb73
// Original witness: test/runtime_audit_w02_purchase_gap_cases_test.dart
// Only the ledger-routed test registrations are retained; runtime NOT_RUN.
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


  // AUD-T01C-W02-034 through AUD-T01C-W02-040, AUD-T01C-W02-057,
  // AUD-T01C-W02-068 through AUD-T01C-W02-074, AUD-T01C-W02-097,
  // AUD-T01C-W02-100, and AUD-T01C-W02-116.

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

  // AUD-T01C-W02-059, AUD-T01C-W02-060, and AUD-T01C-W02-105
  // through AUD-T01C-W02-107.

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

  // AUD-T01C-W02-117 through AUD-T01C-W02-119.

  // AUD-T01C-W02-120.

  // AUD-T01C-W02-121.


  // AUD-T01C-W02-123.

  // AUD-T01C-W02-075.

  // AUD-T01C-W02-076.

  // AUD-T01C-W02-101 and AUD-T01C-W02-108 through AUD-T01C-W02-111.

  // AUD-T01C-W02-102.

  // AUD-T01C-W02-080 through AUD-T01C-W02-090.

  // AUD-T01C-W02-061.

  // AUD-T01C-W02-096.

  // AUD-T01C-W02-001 and AUD-T01C-W02-002.

  // AUD-T01C-W02-024.

  // AUD-T01C-W02-026.

  // AUD-T01C-W02-003, AUD-T01C-W02-014, AUD-T01C-W02-017,
  // AUD-T01C-W02-018, AUD-T01C-W02-021, AUD-T01C-W02-027,
  // AUD-T01C-W02-051,
  // and AUD-T01C-W02-045.

  // AUD-T01C-W02-006.

  // AUD-T01C-W02-004, AUD-T01C-W02-005, AUD-T01C-W02-029,
  // and AUD-T01C-W02-079.

  // AUD-T01C-W02-050 and AUD-T01C-W02-077.

  // AUD-T01C-W02-012, AUD-T01C-W02-015, and AUD-T01C-W02-016.

  // AUD-T01C-W02-013.

  // AUD-T01C-W02-028.


  // AUD-T01C-W02-008, AUD-T01C-W02-031, and AUD-T01C-W02-055.

  // AUD-T01C-W02-064.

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


  // AUD-T01C-W02-095.

  // AUD-T01C-W02-025.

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

  // AUD-T01C-W02-065.

  // AUD-T01C-W02-009, AUD-T01C-W02-010, AUD-T01C-W02-078,
  // and AUD-T01C-W02-091.

  // AUD-T01C-W02-094.

  // AUD-T01C-W02-058.

  // AUD-T01C-W02-066.

  // AUD-T01C-W02-044.

  // AUD-T01C-W02-054.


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
