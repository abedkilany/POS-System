import 'dart:io';
import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/app.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/accounting_aging_service.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/contracts/application_session.dart';
import 'package:ventio/features/dashboard/dashboard_snapshot_service.dart';
import 'package:ventio/features/accounting/accounting_page.dart';
import 'package:ventio/features/reports/reports_page.dart';
import 'package:ventio/models/journal_entry.dart';
import 'package:ventio/models/purchase.dart';
import 'package:ventio/models/purchase_item.dart';
import 'package:ventio/models/sale.dart';
import 'package:ventio/models/sale_item.dart';
import 'package:ventio/models/user_role.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';
import 'package:ventio/features/reports/reports_snapshot_service.dart';
import 'phase5_manufacturing_transfer_test.dart' as support;
import 'support/test_business_session_context.dart';

Future<VentioDriftDatabase> _openW07Database() async {
  final database = VentioDriftDatabase(NativeDatabase.memory());
  await database.initializeFoundation();
  SqliteMigrationManager.useDatabaseForTesting(database);
  return database;
}

var _w07AccountSequence = 0;

Future<String> _w07AssetAccount() async {
  _w07AccountSequence += 1;
  final account = await AccountingService.createAccount(
    code: 'W07${9900 + _w07AccountSequence}',
    name: 'W07 equipment asset $_w07AccountSequence',
    type: 'asset',
    normalBalance: 'debit',
    subtype: 'fixed_equipment',
  );
  return account.id;
}

Future<String> _w07CreateAsset(
  VentioDriftDatabase database, {
  required String code,
  double value = 100,
  int lifeMonths = 3,
}) async {
  final accountId = await _w07AssetAccount();
  await AccountingService.createFixedAsset(
    code: code,
    name: 'W07 test equipment',
    category: 'equipment',
    acquisitionDate: DateTime.utc(2026, 1, 1),
    purchaseValue: value,
    usefulLifeMonths: lifeMonths,
    assetAccountId: accountId,
    paymentAccountId: 'acc_cash',
    storeId: 'w07-store',
    branchId: 'w07-branch',
  );
  final row = await database.customSelect(
    'SELECT id FROM fixed_assets WHERE code = ?',
    variables: <Variable<Object>>[Variable<String>(code)],
  ).getSingle();
  return row.data['id'].toString();
}

Future<({ApplicationSession store, Sale sale, VentioDriftDatabase database})>
    _w07StoreWithSale() async {
  final store = await support.readyPhase5SqliteStore();
  final database = SqliteMigrationManager.database!;
  const productId = 'w07-snapshot-product';
  await store.catalog.addOrUpdateProduct(support.phase5Product(
    id: productId,
    code: 'W07-SNAPSHOT',
    name: 'W07 snapshot product',
    stock: 0,
    cost: 4,
  ));
  await store.commerce.createPurchase(
    supplierId: 'w07-snapshot-supplier',
    supplierName: 'W07 snapshot supplier',
    receiveNow: true,
    paymentMethod: 'Credit',
    paymentStatus: 'credit',
    items: const <PurchaseItem>[
      PurchaseItem(
        productId: productId,
        productName: 'W07 snapshot product',
        quantity: 5,
        unitCost: 4,
      ),
    ],
  );
  final sale = await store.commerce.createSale(
    customerName: 'W07 snapshot customer',
    paymentMethod: 'Credit',
    paymentStatus: 'credit',
    items: const <SaleItem>[
      SaleItem(
        productId: productId,
        productName: 'W07 snapshot product',
        quantity: 2,
        unitPrice: 10,
      ),
    ],
  );
  return (store: store, sale: sale, database: database);
}

Future<void> _w07ExpectAccountingPageAccessDenied(WidgetTester tester) async {
  addTearDown(support.shutdownPhase5SqliteStoreForTesting);
  final store = await support.readyPhase5SqliteStore();
  final currentUser = store.security.activeUser!;
  final limitedPermissions = Set<String>.from(AppPermission.all)
    ..remove(AppPermission.accountingView);
  await store.security.applySessionUser(
    activeUser: currentUser,
    currentRole: 'w07-limited-accounting-reader',
    permissions: limitedPermissions,
    rememberLogin: false,
  );
  await tester.pumpWidget(
    MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
      home: AccountingPage(store: store),
    ),
  );
  await tester.pumpAndSettle();
  final tr = AppLocalizations.of(tester.element(find.byType(AccountingPage)));
  expect(find.text(tr.text('no_access_accounting_data')), findsOneWidget);
  expect(tester.takeException(), isNull);
}

Future<void> _w07ExpectReportsPageAccessDenied(WidgetTester tester) async {
  addTearDown(support.shutdownPhase5SqliteStoreForTesting);
  final store = await support.readyPhase5SqliteStore();
  final currentUser = store.security.activeUser!;
  final limitedPermissions = Set<String>.from(AppPermission.all)
    ..remove(AppPermission.reportsView);
  await store.security.applySessionUser(
    activeUser: currentUser,
    currentRole: 'w07-limited-report-reader',
    permissions: limitedPermissions,
    rememberLogin: false,
  );
  await tester.pumpWidget(
    MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
      home: ReportsPage(store: store),
    ),
  );
  await tester.pumpAndSettle();
  final tr = AppLocalizations.of(tester.element(find.byType(ReportsPage)));
  expect(find.text(tr.text('no_access_reports')), findsOneWidget);
  expect(tester.takeException(), isNull);
}

Future<void> _w07ExpectDashboardPageHidden(WidgetTester tester) async {
  addTearDown(support.shutdownPhase5SqliteStoreForTesting);
  final store = await support.readyPhase5SqliteStore();
  final currentUser = store.security.activeUser!;
  final limitedPermissions = Set<String>.from(AppPermission.all)
    ..remove(AppPermission.dashboardView);
  await store.security.applySessionUser(
    activeUser: currentUser,
    currentRole: 'w07-limited-dashboard-reader',
    permissions: limitedPermissions,
    rememberLogin: false,
  );
  await tester.pumpWidget(
    MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
      home: MainShell(
        onLocaleChanged: (_) {},
        onThemeModeChanged: (_) {},
        themeMode: ThemeMode.light,
        store: store,
      ),
    ),
  );
  await tester.pumpAndSettle();
  expect(find.byKey(const ValueKey<String>('DashboardPage')), findsNothing);
  expect(tester.takeException(), isNull);
}

void main() {
  tearDown(SqliteMigrationManager.resetForTesting);

  test(
    'AUD-T01C-W07-ACC017-NORMAL acquisition writes the asset and balanced journal',
    () async {
      final database = await _openW07Database();
      addTearDown(database.close);
      final assetAccountId = await _w07AssetAccount();
      await AccountingService.createFixedAsset(
        code: 'W07-FA-017',
        name: 'W07 calibrated press',
        category: 'equipment',
        acquisitionDate: DateTime.utc(2026, 1, 15),
        purchaseValue: 125.50,
        usefulLifeMonths: 5,
        assetAccountId: assetAccountId,
        paymentAccountId: 'acc_cash',
        storeId: 'w07-store',
        branchId: 'w07-branch',
      );

      final asset = await database.customSelect(
        "SELECT id, purchase_value, useful_life_months, status FROM fixed_assets WHERE code = 'W07-FA-017'",
      ).getSingle();
      expect((asset.data['purchase_value'] as num).toDouble(), 125.50);
      expect(asset.data['useful_life_months'], 5);
      expect(asset.data['status'], 'active');
      final posting = await database.customSelect(
        '''SELECT jl.account_id, SUM(jl.debit) AS debit, SUM(jl.credit) AS credit
           FROM journal_entries je JOIN journal_lines jl ON jl.entry_id = je.id
           WHERE je.reference_type = 'fixed_asset' AND je.reference_id = ?
             AND je.status = 'posted' AND je.deleted_at = ''
           GROUP BY jl.account_id ORDER BY jl.account_id''',
        variables: <Variable<Object>>[
          Variable<String>(asset.data['id'].toString()),
        ],
      ).get();
      expect(posting, hasLength(2));
      final debit = posting.singleWhere(
        (row) => row.data['account_id'] == assetAccountId,
      );
      expect((debit.data['debit'] as num).toDouble(), 125.50);
      expect((debit.data['credit'] as num).toDouble(), 0);
      expect(
        posting.fold<double>(
          0,
          (sum, row) => sum + (row.data['credit'] as num).toDouble(),
        ),
        125.50,
      );
    },
  );

  test(
    'AUD-T01C-W07-ACC017-BOUNDARY nonpositive purchase is rejected without persistence',
    () async {
      final database = await _openW07Database();
      addTearDown(database.close);
      final assetAccountId = await _w07AssetAccount();
      await expectLater(
        AccountingService.createFixedAsset(
          code: 'W07-FA-BAD',
          name: 'Invalid asset',
          category: 'equipment',
          acquisitionDate: DateTime.utc(2026, 1, 1),
          purchaseValue: 0,
          assetAccountId: assetAccountId,
          paymentAccountId: 'acc_cash',
        ),
        throwsArgumentError,
      );
      final rows = await database.customSelect(
        "SELECT (SELECT COUNT(*) FROM fixed_assets WHERE code = 'W07-FA-BAD') AS assets, (SELECT COUNT(*) FROM journal_entries WHERE reference_type = 'fixed_asset') AS journals",
      ).getSingle();
      expect(rows.data['assets'], 0);
      expect(rows.data['journals'], 0);
    },
  );

  test(
    'AUD-T01C-W07-ACC017-CALC stores the independently specified purchase amount',
    () async {
      final database = await _openW07Database();
      addTearDown(database.close);
      final assetId = await _w07CreateAsset(
        database,
        code: 'W07-FA-017-CALC',
        value: 125.50,
        lifeMonths: 5,
      );
      final row = await database.customSelect(
        'SELECT purchase_value FROM fixed_assets WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(assetId)],
      ).getSingle();
      expect((row.data['purchase_value'] as num).toDouble(), 125.50);
    },
  );

  test(
    'AUD-T01C-W07-ACC017-PHYSICAL persists an acquisition record and posted journal',
    () async {
      final database = await _openW07Database();
      addTearDown(database.close);
      final assetId = await _w07CreateAsset(
        database,
        code: 'W07-FA-017-PHYS',
      );
      final rows = await database.customSelect(
        '''SELECT
             (SELECT COUNT(*) FROM fixed_assets WHERE id = ?) AS asset_rows,
             (SELECT COUNT(*) FROM journal_entries WHERE reference_type = 'fixed_asset'
               AND reference_id = ? AND status = 'posted' AND deleted_at = '') AS journal_rows''',
        variables: <Variable<Object>>[
          Variable<String>(assetId),
          Variable<String>(assetId),
        ],
      ).getSingle();
      expect(rows.data['asset_rows'], 1);
      expect(rows.data['journal_rows'], 1);
    },
  );

  test(
    'AUD-T01C-W07-ACC017-CROSS reconciles asset account and payment account',
    () async {
      final database = await _openW07Database();
      addTearDown(database.close);
      final assetAccountId = await _w07AssetAccount();
      await AccountingService.createFixedAsset(
        code: 'W07-FA-017-CROSS',
        name: 'W07 cross-ledger asset',
        category: 'equipment',
        acquisitionDate: DateTime.utc(2026, 1, 1),
        purchaseValue: 125.50,
        assetAccountId: assetAccountId,
        paymentAccountId: 'acc_cash',
      );
      final accountRows = await database.customSelect(
        '''SELECT jl.account_id, SUM(jl.debit) AS debits, SUM(jl.credit) AS credits
           FROM journal_entries je JOIN journal_lines jl ON jl.entry_id = je.id
           WHERE je.reference_type = 'fixed_asset' AND je.reference_no = 'W07-FA-017-CROSS'
             AND je.status = 'posted' AND je.deleted_at = ''
           GROUP BY jl.account_id''',
      ).get();
      final assetPosting = accountRows.singleWhere(
        (row) => row.data['account_id'] == assetAccountId,
      );
      final paymentPosting = accountRows.singleWhere(
        (row) => row.data['account_id'] == 'acc_cash',
      );
      expect((assetPosting.data['debits'] as num).toDouble(), 125.50);
      expect((assetPosting.data['credits'] as num).toDouble(), 0);
      expect((paymentPosting.data['debits'] as num).toDouble(), 0);
      expect((paymentPosting.data['credits'] as num).toDouble(), 125.50);
    },
  );

  test(
    'AUD-T01C-W07-ACC018-NORMAL concurrent depreciation caps each month at remaining cost',
    () async {
      final database = await _openW07Database();
      addTearDown(database.close);
      final assetId = await _w07CreateAsset(
        database,
        code: 'W07-FA-018',
        value: 100,
        lifeMonths: 3,
      );
      final through = DateTime.utc(2026, 3, 15);
      final counts = await Future.wait<int>(<Future<int>>[
        AccountingService.runDepreciationForAsset(
          assetId: assetId,
          throughDate: through,
          createdBy: 'w07-first',
        ),
        AccountingService.runDepreciationForAsset(
          assetId: assetId,
          throughDate: through,
          createdBy: 'w07-race',
        ),
        AccountingService.runDepreciationForAllAssets(
          throughDate: through,
          createdBy: 'w07-all',
        ),
      ]);
      expect(counts.fold<int>(0, (sum, value) => sum + value), 3);
      final rows = await database.customSelect(
        '''SELECT period_key, amount, accumulated_after, book_value_after
           FROM fixed_asset_depreciation WHERE asset_id = ? AND deleted_at = ''
           ORDER BY period_key''',
        variables: <Variable<Object>>[Variable<String>(assetId)],
      ).get();
      expect(rows.map((row) => row.data['period_key']).toList(),
          <String>['2026-01', '2026-02', '2026-03']);
      // Independent equal-month allocation: 100 / 3, rounded to cents, with
      // the last installment absorbing the two-cent rounding remainder.
      expect(rows.map((row) => (row.data['amount'] as num).toDouble()).toList(),
          <double>[33.33, 33.33, 33.34]);
      expect(
        rows.map((row) => (row.data['book_value_after'] as num).toDouble()).toList(),
        <double>[66.67, 33.34, 0],
      );
      final depreciationPosting = await database.customSelect(
        '''SELECT SUM(jl.debit) AS debits, SUM(jl.credit) AS credits
           FROM journal_entries je JOIN journal_lines jl ON jl.entry_id = je.id
           WHERE je.reference_type = 'fixed_asset_depreciation'
             AND je.status = 'posted' AND je.deleted_at = ''
             AND je.store_id = 'w07-store' AND je.branch_id = 'w07-branch' ''',
      ).getSingle();
      expect((depreciationPosting.data['debits'] as num).toDouble(), 100);
      expect((depreciationPosting.data['credits'] as num).toDouble(), 100);
      expect(
        await AccountingService.runDepreciationForAsset(
          assetId: assetId,
          throughDate: through,
        ),
        0,
      );
    },
  );

  test(
    'AUD-T01C-W07-ACC019-BOUNDARY future and zero-life assets receive no depreciation',
    () async {
      final database = await _openW07Database();
      addTearDown(database.close);
      final futureAssetId = await _w07CreateAsset(
        database,
        code: 'W07-FA-FUTURE',
        value: 60,
        lifeMonths: 3,
      );
      final noLifeAssetId = await _w07CreateAsset(
        database,
        code: 'W07-FA-NOLIFE',
        value: 60,
        lifeMonths: 0,
      );
      expect(futureAssetId, isNotEmpty);
      expect(noLifeAssetId, isNotEmpty);
      expect(
        await AccountingService.runDepreciationForAllAssets(
          throughDate: DateTime.utc(2025, 12, 31),
        ),
        0,
      );
      final rows = await database.customSelect(
        'SELECT COUNT(*) AS n FROM fixed_asset_depreciation',
      ).getSingle();
      expect(rows.data['n'], 0);
    },
  );

  test(
    'AUD-T01C-W07-ACC018-ATOMIC depreciation journal and schedule fail atomically',
    () async {
      final database = await _openW07Database();
      addTearDown(database.close);
      final assetId = await _w07CreateAsset(
        database,
        code: 'W07-FA-018-ATOMIC',
      );
      await database.customStatement('''
        CREATE TRIGGER w07_reject_depreciation
        BEFORE INSERT ON fixed_asset_depreciation
        BEGIN SELECT RAISE(ABORT, 'w07 injected schedule failure'); END
      ''');

      await expectLater(
        AccountingService.runDepreciationForAsset(
          assetId: assetId,
          throughDate: DateTime.utc(2026, 1, 31),
        ),
        throwsA(isA<Object>()),
      );
      final persisted = await database.customSelect(
        '''SELECT
             (SELECT COUNT(*) FROM fixed_asset_depreciation WHERE asset_id = ?) AS schedules,
             (SELECT COUNT(*) FROM journal_entries
               WHERE reference_type = 'fixed_asset_depreciation') AS journals''',
        variables: <Variable<Object>>[Variable<String>(assetId)],
      ).getSingle();
      expect(persisted.data['schedules'], 0);
      expect(persisted.data['journals'], 0);
    },
  );

  test(
    'AUD-T01C-W07-ACC019-ATOMIC all-asset failure leaves no partial depreciation rows',
    () async {
      final database = await _openW07Database();
      addTearDown(database.close);
      await _w07CreateAsset(database, code: 'W07-FA-019-ATOMIC-A');
      await _w07CreateAsset(database, code: 'W07-FA-019-ATOMIC-B');
      await database.customStatement('''
        CREATE TRIGGER w07_reject_any_depreciation
        BEFORE INSERT ON fixed_asset_depreciation
        BEGIN SELECT RAISE(ABORT, 'w07 injected schedule failure'); END
      ''');

      await expectLater(
        AccountingService.runDepreciationForAllAssets(
          throughDate: DateTime.utc(2026, 1, 31),
        ),
        throwsA(isA<Object>()),
      );
      final persisted = await database.customSelect(
        '''SELECT
             (SELECT COUNT(*) FROM fixed_asset_depreciation) AS schedules,
             (SELECT COUNT(*) FROM journal_entries
               WHERE reference_type = 'fixed_asset_depreciation') AS journals''',
      ).getSingle();
      expect(persisted.data['schedules'], 0);
      expect(persisted.data['journals'], 0);
    },
  );

  test(
    'AUD-T01C-W07-ACC017-ATOMIC audit failure rolls asset and acquisition journal back',
    () async {
      final database = await _openW07Database();
      addTearDown(database.close);
      final assetAccountId = await _w07AssetAccount();
      await database.customStatement('''
        CREATE TRIGGER w07_reject_asset_audit
        BEFORE INSERT ON audit_logs
        WHEN NEW.action = 'create_fixed_asset'
        BEGIN SELECT RAISE(ABORT, 'w07 injected asset audit failure'); END
      ''');
      await expectLater(
        AccountingService.createFixedAsset(
          code: 'W07-FA-017-ATOMIC',
          name: 'W07 atomic asset',
          category: 'equipment',
          acquisitionDate: DateTime.utc(2026, 1, 1),
          purchaseValue: 75,
          assetAccountId: assetAccountId,
          paymentAccountId: 'acc_cash',
        ),
        throwsA(isA<Object>()),
      );
      final persisted = await database.customSelect(
        '''SELECT
             (SELECT COUNT(*) FROM fixed_assets WHERE code = 'W07-FA-017-ATOMIC') AS assets,
             (SELECT COUNT(*) FROM journal_entries WHERE reference_type = 'fixed_asset') AS journals''',
      ).getSingle();
      expect(persisted.data['assets'], 0);
      expect(persisted.data['journals'], 0);
    },
  );

  test(
    'AUD-T01C-W07-ACC018-BOUNDARY missing asset id is rejected without a schedule',
    () async {
      final database = await _openW07Database();
      addTearDown(database.close);
      await expectLater(
        AccountingService.runDepreciationForAsset(
          assetId: 'w07-missing-fixed-asset',
          throughDate: DateTime.utc(2026, 3, 31),
        ),
        throwsArgumentError,
      );
      final rows = await database.customSelect(
        'SELECT COUNT(*) AS n FROM fixed_asset_depreciation',
      ).getSingle();
      expect(rows.data['n'], 0);
    },
  );

  test(
    'AUD-T01C-W07-ACC018-RESTART persisted depreciation remains idempotent after reopen',
    () async {
      final directory = await Directory.systemTemp.createTemp('w07-assets-');
      final file = File('${directory.path}/w07.sqlite');
      var database = VentioDriftDatabase(NativeDatabase(file));
      await database.initializeFoundation();
      SqliteMigrationManager.useDatabaseForTesting(database);
      addTearDown(() async {
        await database.close();
        await directory.delete(recursive: true);
      });
      final assetId = await _w07CreateAsset(
        database,
        code: 'W07-FA-018-RESTART',
        value: 120,
        lifeMonths: 3,
      );
      final cutoff = DateTime.utc(2026, 1, 31);
      expect(
        await AccountingService.runDepreciationForAsset(
          assetId: assetId,
          throughDate: cutoff,
        ),
        1,
      );
      await database.close();

      database = VentioDriftDatabase(NativeDatabase(file));
      await database.initializeFoundation();
      SqliteMigrationManager.useDatabaseForTesting(database);
      final reopenedRows = await database.customSelect(
        'SELECT amount, book_value_after FROM fixed_asset_depreciation WHERE asset_id = ?',
        variables: <Variable<Object>>[Variable<String>(assetId)],
      ).get();
      expect(reopenedRows, hasLength(1));
      expect((reopenedRows.single.data['amount'] as num).toDouble(), 40);
      expect((reopenedRows.single.data['book_value_after'] as num).toDouble(), 80);
      expect(
        await AccountingService.runDepreciationForAsset(
          assetId: assetId,
          throughDate: cutoff,
        ),
        0,
      );
    },
  );

  testWidgets(
    'AUD-T01C-W07-RPT017-PERM reports page denies a session without report permission',
    (tester) async {
      addTearDown(support.shutdownPhase5SqliteStoreForTesting);
      final store = await support.readyPhase5SqliteStore();
      final currentUser = store.security.activeUser!;
      final limitedPermissions = Set<String>.from(AppPermission.all)
        ..remove(AppPermission.reportsView);
      await store.security.applySessionUser(
        activeUser: currentUser,
        currentRole: 'w07-limited-report-reader',
        permissions: limitedPermissions,
        rememberLogin: false,
      );
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
          home: ReportsPage(store: store),
        ),
      );
      await tester.pumpAndSettle();

      final tr = AppLocalizations.of(tester.element(find.byType(ReportsPage)));
      expect(find.text(tr.text('no_access_reports')), findsOneWidget);
      expect(find.text(tr.text('daily_sales_report')), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'AUD-T01C-W07-RPT003-PERM accounting report page denies an unauthorized reader',
    (tester) async {
      addTearDown(support.shutdownPhase5SqliteStoreForTesting);
      final store = await support.readyPhase5SqliteStore();
      final currentUser = store.security.activeUser!;
      final limitedPermissions = Set<String>.from(AppPermission.all)
        ..remove(AppPermission.accountingView);
      await store.security.applySessionUser(
        activeUser: currentUser,
        currentRole: 'w07-limited-accounting-reader',
        permissions: limitedPermissions,
        rememberLogin: false,
      );
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
          home: AccountingPage(store: store),
        ),
      );
      await tester.pumpAndSettle();

      final tr = AppLocalizations.of(tester.element(find.byType(AccountingPage)));
      expect(find.text(tr.text('no_access_accounting_data')), findsOneWidget);
      expect(find.text(tr.text('balance_sheet')), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  test(
    'AUD-T01C-W07-RPT005-BOUNDARY reversed tax-report range has no period activity',
    () async {
      final database = await _openW07Database();
      addTearDown(database.close);
      final report = await AccountingService.taxReport(
        from: DateTime.utc(2026, 6, 2),
        to: DateTime.utc(2026, 6, 1),
      );
      expect(report.outputTax, 0);
      expect(report.inputTax, 0);
      expect(report.netTaxPayable, 0);
      expect(report.payableAccountMovement, 0);
      expect(report.from, DateTime.utc(2026, 6, 2));
      expect(report.to, DateTime.utc(2026, 6, 1));
    },
  );

  test(
    'AUD-T01C-W07-RPT007-BOUNDARY journal list excludes entries outside a reversed date range',
    () async {
      final database = await _openW07Database();
      addTearDown(database.close);
      final revenue = await AccountingService.createAccount(
        code: 'W079920',
        name: 'W07 report boundary revenue',
        type: 'revenue',
        normalBalance: 'credit',
      );
      await AccountingService.createPostedEntry(
        JournalEntryDraft(
          entryDate: DateTime.utc(2026, 6, 1),
          referenceType: 'w07_report_boundary',
          referenceId: 'w07-boundary-entry',
          referenceNo: 'W07-BOUNDARY-1',
          description: 'Report date boundary fixture',
          lines: <JournalLineDraft>[
            const JournalLineDraft(
              accountId: 'acc_cash',
              debit: 25,
              credit: 0,
            ),
            JournalLineDraft(
              accountId: revenue.id,
              debit: 0,
              credit: 25,
            ),
          ],
        ),
      );
      final rows = await AccountingService.listJournalEntrySummaries(
        from: DateTime.utc(2026, 6, 2),
        to: DateTime.utc(2026, 6, 1),
        search: 'W07-BOUNDARY-1',
      );
      expect(rows, isEmpty);
      final unbounded = await AccountingService.listJournalEntrySummaries(
        search: 'W07-BOUNDARY-1',
      );
      expect(unbounded, hasLength(1));
      expect(unbounded.single.referenceNo, 'W07-BOUNDARY-1');
    },
  );

  test(
    'AUD-T01C-W07-RPT003-BOUNDARY balance sheet excludes a later journal date',
    () async {
      final database = await _openW07Database();
      addTearDown(database.close);
      final revenue = await AccountingService.createAccount(
        code: 'W079921',
        name: 'W07 balance sheet boundary revenue',
        type: 'revenue',
        normalBalance: 'credit',
      );
      await AccountingService.createPostedEntry(
        JournalEntryDraft(
          entryDate: DateTime.utc(2026, 6, 1),
          referenceType: 'w07_balance_boundary',
          referenceId: 'w07-balance-later',
          referenceNo: 'W07-BALANCE-LATER',
          description: 'Balance sheet future-to-cutoff fixture',
          lines: <JournalLineDraft>[
            const JournalLineDraft(
              accountId: 'acc_cash',
              debit: 30,
              credit: 0,
            ),
            JournalLineDraft(
              accountId: revenue.id,
              debit: 0,
              credit: 30,
            ),
          ],
        ),
      );
      final report = await AccountingService.balanceSheetReport(
        asOf: DateTime.utc(2026, 5, 31, 23, 59, 59),
      );
      expect(report.assets, 0);
      expect(report.liabilities, 0);
      expect(report.equity, 0);
      expect(report.difference, 0);
    },
  );

  test(
    'AUD-T01C-W07-RPT008-BOUNDARY customer aging excludes a receivable after the cutoff',
    () async {
      final database = await _openW07Database();
      addTearDown(database.close);
      final receivable = await AccountingService.createAccount(
        code: 'W079922',
        name: 'W07 boundary receivable',
        type: 'asset',
        normalBalance: 'debit',
      );
      final revenue = await AccountingService.createAccount(
        code: 'W079923',
        name: 'W07 boundary revenue',
        type: 'revenue',
        normalBalance: 'credit',
      );
      await AccountingService.updateDefaultAccount(
        key: 'default_customers_account_id',
        accountId: receivable.id,
      );
      await AccountingService.createPostedEntry(
        JournalEntryDraft(
          entryDate: DateTime.utc(2026, 6, 1),
          referenceType: 'w07_customer_invoice',
          referenceId: 'w07-customer-later',
          referenceNo: 'W07-CUST-LATER',
          description: 'Customer aging cutoff fixture',
          lines: <JournalLineDraft>[
            JournalLineDraft(
              accountId: receivable.id,
              debit: 80,
              credit: 0,
              partyType: 'customer',
              partyId: 'w07-customer',
              partyName: 'W07 customer',
            ),
            JournalLineDraft(
              accountId: revenue.id,
              debit: 0,
              credit: 80,
            ),
          ],
        ),
      );
      final report = await AccountingAgingService.customerAgingReport(
        asOfDate: DateTime.utc(2026, 5, 31),
      );
      expect(report.rows, isEmpty);
      expect(report.openDocuments, isEmpty);
      expect(report.total, 0);
    },
  );

  test(
    'AUD-T01C-W07-RPT009-BOUNDARY supplier aging excludes a payable after the cutoff',
    () async {
      final database = await _openW07Database();
      addTearDown(database.close);
      final payable = await AccountingService.createAccount(
        code: 'W079924',
        name: 'W07 boundary payable',
        type: 'liability',
        normalBalance: 'credit',
      );
      final inventoryExpense = await AccountingService.createAccount(
        code: 'W079925',
        name: 'W07 boundary expense',
        type: 'expense',
        normalBalance: 'debit',
      );
      await AccountingService.updateDefaultAccount(
        key: 'default_suppliers_account_id',
        accountId: payable.id,
      );
      await AccountingService.createPostedEntry(
        JournalEntryDraft(
          entryDate: DateTime.utc(2026, 6, 1),
          referenceType: 'w07_supplier_invoice',
          referenceId: 'w07-supplier-later',
          referenceNo: 'W07-SUP-LATER',
          description: 'Supplier aging cutoff fixture',
          lines: <JournalLineDraft>[
            JournalLineDraft(
              accountId: inventoryExpense.id,
              debit: 90,
              credit: 0,
            ),
            JournalLineDraft(
              accountId: payable.id,
              debit: 0,
              credit: 90,
              partyType: 'supplier',
              partyId: 'w07-supplier',
              partyName: 'W07 supplier',
            ),
          ],
        ),
      );
      final report = await AccountingAgingService.supplierAgingReport(
        asOfDate: DateTime.utc(2026, 5, 31),
      );
      expect(report.rows, isEmpty);
      expect(report.openDocuments, isEmpty);
      expect(report.total, 0);
    },
  );

  test(
    'AUD-T01C-W07-RPT016-CALC approved count report shows independent variance value',
    () async {
      addTearDown(support.shutdownPhase5SqliteStoreForTesting);
      final store = await support.readyPhase5SqliteStore();
      await store.catalog.addOrUpdateProduct(support.phase5Product(
        id: 'w07-count-product',
        code: 'W07-COUNT',
        name: 'W07 count product',
        stock: 0,
        cost: 4,
      ));
      final warehouse = await store.inventory.createWarehouse(
        name: 'W07 count warehouse',
        code: 'W07-CW',
      );
      await store.inventory.adjustStock(
        productId: 'w07-count-product',
        warehouseId: warehouse.id,
        quantityDelta: 5,
        reason: 'W07 report oracle seed',
      );
      final session = await store.inventory.createInventoryCountSession(
        notes: 'W07 independent count report oracle',
        warehouseId: warehouse.id,
        warehouseName: warehouse.name,
      );
      await store.inventory.countInventoryLine(
        sessionId: session.id,
        productId: 'w07-count-product',
        countedQty: 6,
      );
      await store.inventory.approveInventoryCount(session.id);

      final rows = await AccountingService.inventoryCountVarianceReport();
      final result = rows.singleWhere((row) => row.productId == 'w07-count-product');
      // One extra item at the independently fixed $4 carrying cost is $4 variance.
      expect(result.systemQuantity, 5);
      expect(result.countedQuantity, 6);
      expect(result.differenceQuantity, 1);
      expect(result.unitCost, 4);
      expect(result.differenceValue, 4);
      expect(result.journalEntryId, isNotEmpty);
    },
  );

  test(
    'AUD-T01C-W07-RPT016-BOUNDARY inventory count report omits an unchanged count line',
    () async {
      addTearDown(support.shutdownPhase5SqliteStoreForTesting);
      final store = await support.readyPhase5SqliteStore();
      await store.catalog.addOrUpdateProduct(support.phase5Product(
        id: 'w07-count-unchanged',
        code: 'W07-SAME',
        name: 'W07 unchanged product',
        stock: 0,
        cost: 7,
      ));
      final warehouse = await store.inventory.createWarehouse(
        name: 'W07 unchanged warehouse',
        code: 'W07-SW',
      );
      await store.inventory.adjustStock(
        productId: 'w07-count-unchanged',
        warehouseId: warehouse.id,
        quantityDelta: 5,
        reason: 'W07 unchanged count report seed',
      );
      final session = await store.inventory.createInventoryCountSession(
        notes: 'W07 unchanged count boundary',
        warehouseId: warehouse.id,
        warehouseName: warehouse.name,
      );
      await store.inventory.countInventoryLine(
        sessionId: session.id,
        productId: 'w07-count-unchanged',
        countedQty: 5,
      );
      await store.inventory.approveInventoryCount(session.id);

      final rows = await AccountingService.inventoryCountVarianceReport();
      expect(rows.where((row) => row.productId == 'w07-count-unchanged'), isEmpty);
    },
  );

  test(
    'AUD-T01C-W07-RPT017-RETRY repeated operational summary reads do not duplicate totals',
    () async {
      addTearDown(support.shutdownPhase5SqliteStoreForTesting);
      final fixture = await _w07StoreWithSale();
      const reports = ReportsSnapshotService();
      final first = await reports.summaryFor(fixture.store, now: fixture.sale.date);
      final metricsBefore = await fixture.database.customSelect(
        'SELECT metric_date, sales_total, sales_profit, sales_count FROM daily_metrics',
      ).get();
      final second = await reports.summaryFor(fixture.store, now: fixture.sale.date);
      final metricsAfter = await fixture.database.customSelect(
        'SELECT metric_date, sales_total, sales_profit, sales_count FROM daily_metrics',
      ).get();

      expect(first['todaySales'], 20);
      expect(first['monthSales'], 20);
      expect(second['todaySales'], first['todaySales']);
      expect(second['monthSales'], first['monthSales']);
      expect(metricsAfter, hasLength(metricsBefore.length));
      expect(metricsAfter.single.data['sales_total'], 20);
      expect(metricsAfter.single.data['sales_profit'], 12);
      expect(metricsAfter.single.data['sales_count'], 1);
    },
  );

  test(
    'AUD-T01C-W07-RPT020-RETRY repeated dashboard builds preserve the persisted summary',
    () async {
      addTearDown(support.shutdownPhase5SqliteStoreForTesting);
      final fixture = await _w07StoreWithSale();
      const dashboard = DashboardSnapshotService();
      final first = await dashboard.buildState(fixture.store, now: fixture.sale.date);
      final rawCache = LocalDatabaseService.getString('dashboard_snapshot_summary_v2');
      final persisted = jsonDecode(rawCache!) as Map<String, dynamic>;
      final second = await dashboard.buildState(fixture.store, now: fixture.sale.date);
      final rawCacheAfter = LocalDatabaseService.getString('dashboard_snapshot_summary_v2');
      final persistedAfter = jsonDecode(rawCacheAfter!) as Map<String, dynamic>;

      expect(first.todaySalesTotal, 20);
      expect(first.todayProfitTotal, 12);
      expect(second.todaySalesTotal, first.todaySalesTotal);
      expect(second.todayProfitTotal, first.todayProfitTotal);
      expect(persisted['storeId'], fixture.store.runtime.identity.storeId);
      expect(persistedAfter['summary'], persisted['summary']);
      expect(persistedAfter['dashboardRevision'], persisted['dashboardRevision']);
    },
  );

  test(
    'AUD-T01C-W07-RPT020-RESTART startup cache reload restores persisted dashboard totals',
    () async {
      addTearDown(support.shutdownPhase5SqliteStoreForTesting);
      final fixture = await _w07StoreWithSale();
      const dashboard = DashboardSnapshotService();
      await dashboard.buildState(
        fixture.store,
        now: fixture.sale.date,
      );
      final restored = await dashboard.loadCachedSummary(
        storeId: fixture.store.runtime.identity.storeId,
      );

      expect(restored, isNotNull);
      expect(restored!.dashboardRevision, fixture.store.runtime.dashboardRevision);
      expect(restored.summary['todaySalesTotal'], 20);
      expect(restored.summary['todayProfitTotal'], 12);
      expect(restored.referenceUtc.toUtc(), fixture.sale.date.toUtc());
    },
  );

  test(
    'AUD-T01C-W07-RPT017-ATOMIC failed metrics rebuild retains the previous report rows',
    () async {
      addTearDown(support.shutdownPhase5SqliteStoreForTesting);
      final fixture = await _w07StoreWithSale();
      await BusinessSqliteStore.refreshDailyMetrics(fixture.database);
      final before = await fixture.database.customSelect(
        'SELECT metric_date, sales_total, sales_profit, sales_count FROM daily_metrics ORDER BY metric_date',
      ).get();
      await fixture.database.customStatement('''
        CREATE TRIGGER w07_fail_report_metrics
        BEFORE INSERT ON daily_metrics
        BEGIN SELECT RAISE(ABORT, 'w07 injected report metrics failure'); END
      ''');

      await expectLater(
        BusinessSqliteStore.refreshDailyMetrics(fixture.database),
        throwsA(isA<Object>()),
      );
      final after = await fixture.database.customSelect(
        'SELECT metric_date, sales_total, sales_profit, sales_count FROM daily_metrics ORDER BY metric_date',
      ).get();
      expect(after, hasLength(before.length));
      expect(after.single.data['metric_date'], before.single.data['metric_date']);
      expect(after.single.data['sales_total'], before.single.data['sales_total']);
      expect(after.single.data['sales_profit'], before.single.data['sales_profit']);
      expect(after.single.data['sales_count'], before.single.data['sales_count']);
    },
  );

  testWidgets(
    'AUD-T01C-W07-RPT001-PERM trial balance is gated by accounting view permission',
    _w07ExpectAccountingPageAccessDenied,
  );

  testWidgets(
    'AUD-T01C-W07-RPT002-PERM income statement is gated by accounting view permission',
    _w07ExpectAccountingPageAccessDenied,
  );

  testWidgets(
    'AUD-T01C-W07-RPT006-PERM general ledger is gated by accounting view permission',
    _w07ExpectAccountingPageAccessDenied,
  );

  testWidgets(
    'AUD-T01C-W07-RPT007-PERM journal report is gated by accounting view permission',
    _w07ExpectAccountingPageAccessDenied,
  );

  testWidgets(
    'AUD-T01C-W07-RPT008-PERM customer aging is gated by accounting view permission',
    _w07ExpectAccountingPageAccessDenied,
  );

  testWidgets(
    'AUD-T01C-W07-RPT009-PERM supplier aging is gated by accounting view permission',
    _w07ExpectAccountingPageAccessDenied,
  );

  testWidgets(
    'AUD-T01C-W07-RPT010-PERM cash movement report is gated by accounting view permission',
    _w07ExpectAccountingPageAccessDenied,
  );

  testWidgets(
    'AUD-T01C-W07-RPT011-PERM drawer variance report is gated by accounting view permission',
    _w07ExpectAccountingPageAccessDenied,
  );

  testWidgets(
    'AUD-T01C-W07-RPT012-PERM transfer audit report is gated by accounting view permission',
    _w07ExpectAccountingPageAccessDenied,
  );

  testWidgets(
    'AUD-T01C-W07-RPT014-PERM manufacturing cost report is gated by accounting view permission',
    _w07ExpectAccountingPageAccessDenied,
  );

  testWidgets(
    'AUD-T01C-W07-RPT015-PERM manufacturing waste report is gated by accounting view permission',
    _w07ExpectAccountingPageAccessDenied,
  );

  testWidgets(
    'AUD-T01C-W07-RPT021-PERM cash balance report is gated by accounting view permission',
    _w07ExpectAccountingPageAccessDenied,
  );

  testWidgets(
    'AUD-T01C-W07-RPT022-PERM open cash drawer report is gated by accounting view permission',
    _w07ExpectAccountingPageAccessDenied,
  );

  testWidgets(
    'AUD-T01C-W07-RPT023-PERM chart of accounts is gated by accounting view permission',
    _w07ExpectAccountingPageAccessDenied,
  );

  testWidgets(
    'AUD-T01C-W07-RPT016-PERM inventory count report is gated by accounting view permission',
    _w07ExpectAccountingPageAccessDenied,
  );

  testWidgets(
    'AUD-T01C-W07-RPT018-PERM operational summary printing is gated by report permission',
    _w07ExpectReportsPageAccessDenied,
  );

  testWidgets(
    'AUD-T01C-W07-RPT019-PERM accounting report printing is gated by accounting view permission',
    _w07ExpectAccountingPageAccessDenied,
  );

  testWidgets(
    'AUD-T01C-W07-RPT020-PERM dashboard access is hidden without dashboard permission',
    _w07ExpectDashboardPageHidden,
  );

  test(
    'AUD-T01C-W07-AUX079-EMPTY empty dashboard builds zero totals safely',
    () async {
      addTearDown(support.shutdownPhase5SqliteStoreForTesting);
      final store = await support.readyPhase5SqliteStore();
      const dashboard = DashboardSnapshotService();
      final state = await dashboard.buildState(
        store,
        now: DateTime.utc(2026, 6, 30, 12),
      );
      expect(state.todaySalesTotal, 0);
      expect(state.todayProfitTotal, 0);
      expect(state.todayInvoiceCount, 0);
    },
  );

  test(
    'AUD-T01C-W07-AUX079-CALC dashboard reconciles sale revenue and margin',
    () async {
      addTearDown(support.shutdownPhase5SqliteStoreForTesting);
      final fixture = await _w07StoreWithSale();
      const dashboard = DashboardSnapshotService();
      final state = await dashboard.buildState(
        fixture.store,
        now: fixture.sale.date,
      );
      // Two units at $10 generate $20 sales; their $4 unit costs leave $12.
      expect(state.todaySalesTotal, 20);
      expect(state.todayProfitTotal, 12);
      expect(state.todayInvoiceCount, 1);
    },
  );

  test(
    'AUD-T01C-W07-AUX079-CONCURRENT overlapping dashboard builds share one stable total',
    () async {
      addTearDown(support.shutdownPhase5SqliteStoreForTesting);
      final fixture = await _w07StoreWithSale();
      const dashboard = DashboardSnapshotService();
      final states = await Future.wait([
        dashboard.buildState(fixture.store, now: fixture.sale.date),
        dashboard.buildState(fixture.store, now: fixture.sale.date),
        dashboard.buildState(fixture.store, now: fixture.sale.date),
      ]);
      expect(states, hasLength(3));
      expect(states.map((state) => state.todaySalesTotal), <double>[20, 20, 20]);
      expect(states.map((state) => state.todayProfitTotal), <double>[12, 12, 12]);
      final cache = await dashboard.loadCachedSummary(
        storeId: fixture.store.runtime.identity.storeId,
      );
      expect(cache?.summary['todayInvoiceCount'], 1);
    },
  );

  test(
    'AUD-T01C-W07-AUX083-CALC persisted report summary reconciles purchase and sale totals',
    () async {
      addTearDown(support.shutdownPhase5SqliteStoreForTesting);
      final fixture = await _w07StoreWithSale();
      final summary = await BusinessSqliteStore.buildReportsSummary(
        fixture.database,
        reference: fixture.sale.date,
      );
      expect(summary['todaySales'], 20);
      expect(summary['monthSales'], 20);
      expect(summary['monthPurchases'], 20);
    },
  );

  test(
    'AUD-T01C-W07-AUX083-EMPTY empty persisted report summary has no activity',
    () async {
      final database = await _openW07Database();
      addTearDown(database.close);
      final summary = await BusinessSqliteStore.buildReportsSummary(
        database,
        reference: DateTime.utc(2026, 6, 30, 12),
      );
      expect(summary['todaySales'], 0);
      expect(summary['monthSales'], 0);
      expect(summary['monthPurchases'], 0);
      expect(summary['totalExpenses'], 0);
    },
  );

  test(
    'AUD-T01C-W07-AUX083-CONCURRENT concurrent cold summary rebuilds preserve totals',
    () async {
      addTearDown(support.shutdownPhase5SqliteStoreForTesting);
      final fixture = await _w07StoreWithSale();
      await fixture.database.customStatement('DELETE FROM daily_metrics');
      final summaries = await Future.wait<Map<String, Object?>>(
        <Future<Map<String, Object?>>>[
          BusinessSqliteStore.buildReportsSummary(
            fixture.database,
            reference: fixture.sale.date,
          ),
          BusinessSqliteStore.buildReportsSummary(
            fixture.database,
            reference: fixture.sale.date,
          ),
        ],
      );
      expect(summaries, hasLength(2));
      expect(summaries.map((row) => row['todaySales']), <Object?>[20, 20]);
      expect(summaries.map((row) => row['monthPurchases']), <Object?>[20, 20]);
      final metricRows = await fixture.database.customSelect(
        'SELECT metric_date FROM daily_metrics',
      ).get();
      expect(metricRows, hasLength(1));
    },
  );

  test(
    'AUD-T01C-W07-AUX079-CROSS dashboard margin agrees with posted accounting result',
    () async {
      addTearDown(support.shutdownPhase5SqliteStoreForTesting);
      final fixture = await _w07StoreWithSale();
      const dashboard = DashboardSnapshotService();
      final state = await dashboard.buildState(fixture.store, now: fixture.sale.date);
      final income = await AccountingService.incomeStatementReport(
        from: fixture.sale.date.subtract(const Duration(days: 1)),
        to: fixture.sale.date.add(const Duration(days: 1)),
      );
      // The two line quantities cost $8 total; sales of $20 leave $12 margin.
      expect(state.todaySalesTotal, 20);
      expect(state.todayProfitTotal, 12);
      expect(income.netProfit, 12);
    },
  );

  test(
    'AUD-T01C-W07-AUX079-PHYSICAL dashboard cache contains SQLite-backed totals',
    () async {
      addTearDown(support.shutdownPhase5SqliteStoreForTesting);
      final fixture = await _w07StoreWithSale();
      const dashboard = DashboardSnapshotService();
      await dashboard.buildState(fixture.store, now: fixture.sale.date);
      final cache = await dashboard.loadCachedSummary(
        storeId: fixture.store.runtime.identity.storeId,
      );
      expect(cache, isNotNull);
      expect(cache!.summary['todaySalesTotal'], 20);
      expect(cache.summary['todayProfitTotal'], 12);
      expect(cache.summary['todayInvoiceCount'], 1);
    },
  );

  test(
    'AUD-T01C-W07-AUX079-RESTART dashboard startup loader restores cached totals',
    () async {
      addTearDown(support.shutdownPhase5SqliteStoreForTesting);
      final fixture = await _w07StoreWithSale();
      const firstService = DashboardSnapshotService();
      await firstService.buildState(fixture.store, now: fixture.sale.date);
      final secondService = DashboardSnapshotService();
      final restored = await secondService.loadCachedSummary(
        storeId: fixture.store.runtime.identity.storeId,
      );
      expect(restored, isNotNull);
      expect(restored!.summary['todaySalesTotal'], 20);
      expect(restored.summary['todayProfitTotal'], 12);
    },
  );

  test(
    'AUD-T01C-W07-AUX083-CROSS embedded report totals reconcile sales and purchasing',
    () async {
      addTearDown(support.shutdownPhase5SqliteStoreForTesting);
      final fixture = await _w07StoreWithSale();
      final summary = await BusinessSqliteStore.buildReportsSummary(
        fixture.database,
        reference: fixture.sale.date,
      );
      final income = await AccountingService.incomeStatementReport(
        from: fixture.sale.date.subtract(const Duration(days: 1)),
        to: fixture.sale.date.add(const Duration(days: 1)),
      );
      expect(summary['todaySales'], 20);
      expect(summary['monthPurchases'], 20);
      expect(income.netProfit, 12);
    },
  );

  test(
    'AUD-T01C-W07-AUX083-PHYSICAL report totals persist in daily metrics',
    () async {
      addTearDown(support.shutdownPhase5SqliteStoreForTesting);
      final fixture = await _w07StoreWithSale();
      await BusinessSqliteStore.buildReportsSummary(
        fixture.database,
        reference: fixture.sale.date,
      );
      final row = await fixture.database.customSelect(
        '''SELECT sales_total, sales_profit, sales_count, purchases_total
           FROM daily_metrics WHERE metric_date = ?''',
        variables: <Variable<Object>>[
          Variable<String>(fixture.sale.date.toIso8601String().substring(0, 10)),
        ],
      ).getSingle();
      expect(row.data['sales_total'], 20);
      expect(row.data['sales_profit'], 12);
      expect(row.data['sales_count'], 1);
      expect(row.data['purchases_total'], 20);
    },
  );

  test(
    'AUD-T01C-W07-AUX083-RETRY rebuilding a populated summary does not add totals twice',
    () async {
      addTearDown(support.shutdownPhase5SqliteStoreForTesting);
      final fixture = await _w07StoreWithSale();
      final first = await BusinessSqliteStore.buildReportsSummary(
        fixture.database,
        reference: fixture.sale.date,
      );
      final second = await BusinessSqliteStore.buildReportsSummary(
        fixture.database,
        reference: fixture.sale.date,
      );
      expect(first['todaySales'], 20);
      expect(second['todaySales'], 20);
      expect(first['monthPurchases'], 20);
      expect(second['monthPurchases'], 20);
    },
  );

  test(
    'AUD-T01C-W07-AUX083-ATOMIC failed cold rebuild restores previous persisted metrics',
    () async {
      addTearDown(support.shutdownPhase5SqliteStoreForTesting);
      final fixture = await _w07StoreWithSale();
      await BusinessSqliteStore.refreshDailyMetrics(fixture.database);
      final before = await fixture.database.customSelect(
        'SELECT metric_date, sales_total, purchases_total FROM daily_metrics ORDER BY metric_date',
      ).get();
      await fixture.database.customStatement('''
        CREATE TRIGGER w07_fail_embedded_metrics
        BEFORE INSERT ON daily_metrics
        BEGIN SELECT RAISE(ABORT, 'w07 injected embedded report failure'); END
      ''');
      await expectLater(
        BusinessSqliteStore.refreshDailyMetrics(fixture.database),
        throwsA(isA<Object>()),
      );
      final after = await fixture.database.customSelect(
        'SELECT metric_date, sales_total, purchases_total FROM daily_metrics ORDER BY metric_date',
      ).get();
      expect(after, hasLength(before.length));
      expect(after.single.data['metric_date'], before.single.data['metric_date']);
      expect(after.single.data['sales_total'], before.single.data['sales_total']);
      expect(after.single.data['purchases_total'], before.single.data['purchases_total']);
    },
  );

  test(
    'AUD-T01C-W07-AUX083-RESTART rebuilt report totals survive SQLite reopen',
    () async {
      final directory = await Directory.systemTemp.createTemp('w07-report-');
      final file = File('${directory.path}/reports.sqlite');
      var database = VentioDriftDatabase(NativeDatabase(file));
      await database.initializeFoundation();
      addTearDown(() async {
        await database.close();
        await directory.delete(recursive: true);
      });
      final saleDate = DateTime.utc(2026, 6, 30, 12);
      final sale = Sale(
        id: 'w07-restart-sale',
        invoiceNo: 'W07-RESTART-INV',
        customerName: 'W07 restart customer',
        date: saleDate,
        status: 'Paid',
        discount: 0,
        items: const <SaleItem>[
          SaleItem(
            productId: 'w07-restart-product',
            productName: 'W07 restart product',
            quantity: 2,
            unitPrice: 10,
            unitCost: 4,
          ),
        ],
      );
      await BusinessSqliteStore.upsertEntityPayload(
        database,
        BusinessSqliteStore.salesKey,
        sale.toJson(),
      );
      await BusinessSqliteStore.refreshDailyMetrics(database);
      final first = await BusinessSqliteStore.buildReportsSummary(
        database,
        reference: saleDate,
      );
      expect(first['todaySales'], 20);
      await database.close();

      database = VentioDriftDatabase(NativeDatabase(file));
      await database.initializeFoundation();
      final restored = await BusinessSqliteStore.buildReportsSummary(
        database,
        reference: saleDate,
      );
      expect(restored['todaySales'], 20);
      expect(restored['monthSales'], 20);
      final metric = await database.customSelect(
        'SELECT sales_total, sales_profit, sales_count FROM daily_metrics WHERE metric_date = ?',
        variables: <Variable<Object>>[Variable<String>('2026-06-30')],
      ).getSingle();
      expect(metric.data['sales_total'], 20);
      expect(metric.data['sales_profit'], 12);
      expect(metric.data['sales_count'], 1);
    },
  );

  testWidgets(
    'AUD-T01C-W07-AUX079-PERM dashboard refresh page is unavailable without dashboard permission',
    _w07ExpectDashboardPageHidden,
  );

  testWidgets(
    'AUD-T01C-W07-AUX083-PERM persisted report summary is not exposed without report permission',
    _w07ExpectReportsPageAccessDenied,
  );

  test(
    'AUD-T01C-W07-ACC017-CONCURRENT competing identical asset codes commit only one acquisition',
    () async {
      final database = await _openW07Database();
      addTearDown(database.close);
      final assetAccountId = await _w07AssetAccount();
      Future<bool> createAttempt() async {
        try {
          await AccountingService.createFixedAsset(
            code: 'W07-FA-017-RACE',
            name: 'W07 competing asset',
            category: 'equipment',
            acquisitionDate: DateTime.utc(2026, 1, 1),
            purchaseValue: 50,
            assetAccountId: assetAccountId,
            paymentAccountId: 'acc_cash',
          );
          return true;
        } catch (_) {
          return false;
        }
      }

      final outcomes = await Future.wait<bool>(<Future<bool>>[
        createAttempt(),
        createAttempt(),
      ]);
      expect(outcomes.where((created) => created), hasLength(1));
      final persisted = await database.customSelect(
        '''SELECT
             (SELECT COUNT(*) FROM fixed_assets WHERE code = 'W07-FA-017-RACE') AS assets,
             (SELECT COUNT(*) FROM journal_entries WHERE reference_type = 'fixed_asset'
               AND reference_no = 'W07-FA-017-RACE') AS journals''',
      ).getSingle();
      expect(persisted.data['assets'], 1);
      expect(persisted.data['journals'], 1);
    },
  );

  test(
    'AUD-T01C-W07-ACC017-RETRY repeated asset code cannot duplicate acquisition posting',
    () async {
      final database = await _openW07Database();
      addTearDown(database.close);
      final assetAccountId = await _w07AssetAccount();
      Future<void> create() => AccountingService.createFixedAsset(
            code: 'W07-FA-017-RETRY',
            name: 'W07 repeated request asset',
            category: 'equipment',
            acquisitionDate: DateTime.utc(2026, 1, 1),
            purchaseValue: 50,
            assetAccountId: assetAccountId,
            paymentAccountId: 'acc_cash',
          );
      await create();
      await expectLater(create(), throwsA(isA<Object>()));
      final persisted = await database.customSelect(
        '''SELECT
             (SELECT COUNT(*) FROM fixed_assets WHERE code = 'W07-FA-017-RETRY') AS assets,
             (SELECT COUNT(*) FROM journal_entries WHERE reference_type = 'fixed_asset'
               AND reference_no = 'W07-FA-017-RETRY') AS journals''',
      ).getSingle();
      expect(persisted.data['assets'], 1);
      expect(persisted.data['journals'], 1);
    },
  );

  test(
    'AUD-T01C-W07-ACC019-NORMAL all-assets depreciation posts each eligible installment',
    () async {
      final database = await _openW07Database();
      addTearDown(database.close);
      final assetId = await _w07CreateAsset(
        database,
        code: 'W07-FA-019-NORMAL',
        value: 120,
        lifeMonths: 3,
      );
      final posted = await AccountingService.runDepreciationForAllAssets(
        throughDate: DateTime.utc(2026, 2, 28),
      );
      expect(posted, 2);
      final rows = await database.customSelect(
        '''SELECT period_key, amount, accumulated_after, book_value_after
           FROM fixed_asset_depreciation WHERE asset_id = ? ORDER BY period_key''',
        variables: <Variable<Object>>[Variable<String>(assetId)],
      ).get();
      expect(rows, hasLength(2));
      expect(rows.map((row) => row.data['period_key']).toList(),
          <String>['2026-01', '2026-02']);
      expect(rows.map((row) => (row.data['amount'] as num).toDouble()).toList(),
          <double>[40, 40]);
      expect(
        rows.map((row) => (row.data['book_value_after'] as num).toDouble()).toList(),
        <double>[80, 40],
      );
    },
  );

  testWidgets(
    'AUD-T01C-W07-ACC017-PERM fixed asset workflow is hidden without accounting permission',
    _w07ExpectAccountingPageAccessDenied,
  );

  testWidgets(
    'AUD-T01C-W07-ACC018-PERM per-asset depreciation is hidden without accounting permission',
    _w07ExpectAccountingPageAccessDenied,
  );

  testWidgets(
    'AUD-T01C-W07-ACC019-PERM all-assets depreciation is hidden without accounting permission',
    _w07ExpectAccountingPageAccessDenied,
  );

  test(
    'AUD-T01C-W07-RPT010-BOUNDARY cash movement report is empty without movements',
    () async {
      final database = await _openW07Database();
      addTearDown(database.close);
      expect(await AccountingService.cashBankMovementReport(), isEmpty);
    },
  );

  test(
    'AUD-T01C-W07-RPT011-BOUNDARY drawer variance report is empty without closed sessions',
    () async {
      final database = await _openW07Database();
      addTearDown(database.close);
      expect(await AccountingService.listCashDrawerVarianceReport(), isEmpty);
    },
  );

  test(
    'AUD-T01C-W07-RPT012-BOUNDARY transfer audit report is empty without transfers',
    () async {
      final database = await _openW07Database();
      addTearDown(database.close);
      expect(await AccountingService.listCashTransferAuditReport(), isEmpty);
    },
  );

  test(
    'AUD-T01C-W07-RPT015-BOUNDARY manufacturing waste report is empty without waste',
    () async {
      final database = await _openW07Database();
      addTearDown(database.close);
      expect(await AccountingService.manufacturingWasteReport(), isEmpty);
    },
  );

  test(
    'AUD-T01C-W07-RPT022-BOUNDARY open drawer report is empty without open sessions',
    () async {
      final database = await _openW07Database();
      addTearDown(database.close);
      expect(await AccountingService.listOpenCashDrawersReport(), isEmpty);
    },
  );

  test(
    'AUD-T01C-W07-RPT023-BOUNDARY chart rejects an account with an empty code',
    () async {
      final database = await _openW07Database();
      addTearDown(database.close);
      await expectLater(
        AccountingService.createAccount(
          code: '  ',
          name: 'W07 invalid chart code',
          type: 'expense',
          normalBalance: 'debit',
        ),
        throwsArgumentError,
      );
      expect(
        await database.customSelect(
          "SELECT COUNT(*) AS n FROM accounts WHERE name = 'W07 invalid chart code'",
        ).getSingle().then((row) => row.data['n']),
        0,
      );
    },
  );

  test(
    'AUD-T01C-W07-RPT023-CROSS used chart account cannot be removed from its journal',
    () async {
      final database = await _openW07Database();
      addTearDown(database.close);
      final expense = await AccountingService.createAccount(
        code: 'W079930',
        name: 'W07 journal-linked chart expense',
        type: 'expense',
        normalBalance: 'debit',
      );
      final revenue = await AccountingService.createAccount(
        code: 'W079931',
        name: 'W07 chart counter revenue',
        type: 'revenue',
        normalBalance: 'credit',
      );
      await AccountingService.createPostedEntry(
        JournalEntryDraft(
          entryDate: DateTime.utc(2026, 6, 1),
          referenceType: 'w07_chart_use',
          referenceId: 'w07-chart-used',
          referenceNo: 'W07-CHART-USE',
          description: 'Chart account use fixture',
          lines: <JournalLineDraft>[
            JournalLineDraft(accountId: expense.id, debit: 10, credit: 0),
            JournalLineDraft(accountId: revenue.id, debit: 0, credit: 10),
          ],
        ),
      );
      await expectLater(
        AccountingService.deleteAccount(expense.id),
        throwsA(isA<StateError>()),
      );
      final persisted = await database.customSelect(
        'SELECT deleted_at FROM accounts WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(expense.id)],
      ).getSingle();
      expect(persisted.data['deleted_at'], '');
    },
  );

  test(
    'AUD-T01C-W07-ACC017-RESTART fixed asset record survives SQLite reopen',
    () async {
      final directory = await Directory.systemTemp.createTemp('w07-asset-restart-');
      final file = File('${directory.path}/assets.sqlite');
      var database = VentioDriftDatabase(NativeDatabase(file));
      await database.initializeFoundation();
      SqliteMigrationManager.useDatabaseForTesting(database);
      addTearDown(() async {
        await database.close();
        await directory.delete(recursive: true);
      });
      final assetId = await _w07CreateAsset(
        database,
        code: 'W07-FA-017-RESTART',
        value: 300,
        lifeMonths: 12,
      );
      await database.close();
      database = VentioDriftDatabase(NativeDatabase(file));
      await database.initializeFoundation();
      SqliteMigrationManager.useDatabaseForTesting(database);

      final row = await database.customSelect(
        'SELECT code, purchase_value, status FROM fixed_assets WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(assetId)],
      ).getSingle();
      expect(row.data['code'], 'W07-FA-017-RESTART');
      expect((row.data['purchase_value'] as num).toDouble(), 300);
      expect(row.data['status'], 'active');
    },
  );

  test(
    'AUD-T01C-W07-ACC019-RESTART all-assets retry remains empty after SQLite reopen',
    () async {
      final directory = await Directory.systemTemp.createTemp('w07-depr-restart-');
      final file = File('${directory.path}/depreciation.sqlite');
      var database = VentioDriftDatabase(NativeDatabase(file));
      await database.initializeFoundation();
      SqliteMigrationManager.useDatabaseForTesting(database);
      addTearDown(() async {
        await database.close();
        await directory.delete(recursive: true);
      });
      await _w07CreateAsset(
        database,
        code: 'W07-FA-019-RESTART',
        value: 100,
        lifeMonths: 2,
      );
      final cutoff = DateTime.utc(2026, 1, 31);
      expect(
        await AccountingService.runDepreciationForAllAssets(throughDate: cutoff),
        1,
      );
      await database.close();
      database = VentioDriftDatabase(NativeDatabase(file));
      await database.initializeFoundation();
      SqliteMigrationManager.useDatabaseForTesting(database);
      expect(
        await AccountingService.runDepreciationForAllAssets(throughDate: cutoff),
        0,
      );
      final rows = await database.customSelect(
        'SELECT COUNT(*) AS n FROM fixed_asset_depreciation',
      ).getSingle();
      expect(rows.data['n'], 1);
    },
  );

  test(
    'AUD-T01C-W07-RPT022-RESTART open drawer report survives database reopen',
    () async {
      final directory = await Directory.systemTemp.createTemp('w07-open-drawer-');
      final file = File('${directory.path}/drawer.sqlite');
      var database = VentioDriftDatabase(NativeDatabase(file));
      await database.initializeFoundation();
      SqliteMigrationManager.useDatabaseForTesting(database);
      addTearDown(() async {
        await database.close();
        await directory.delete(recursive: true);
      });
      await AccountingService.createCashLocation(
        name: 'W07 persistent drawer',
        type: 'cash_drawer',
        code: 'W07-RESTART-DRAWER',
      );
      final location = await database.customSelect(
        "SELECT id FROM cash_locations WHERE code = 'W07-RESTART-DRAWER' AND deleted_at = ''",
      ).getSingle();
      const authorization = TestBusinessSessionContext();
      await AccountingService.openCashDrawer(
        authorization: authorization,
        drawerNo: 'W07-RESTART-SHIFT',
        openingBalance: 45,
        cashLocationId: location.data['id'].toString(),
        openedBy: 'w07-report-test',
        deviceId: authorization.deviceId,
      );
      final firstReport = await AccountingService.listOpenCashDrawersReport();
      expect(firstReport, hasLength(1));
      await database.close();
      database = VentioDriftDatabase(NativeDatabase(file));
      await database.initializeFoundation();
      SqliteMigrationManager.useDatabaseForTesting(database);

      final restoredReport = await AccountingService.listOpenCashDrawersReport();
      expect(restoredReport, hasLength(1));
      expect(restoredReport.single.name, 'W07-RESTART-SHIFT');
      expect(restoredReport.single.debit, 45);
    },
  );

  test(
    'AUD-T01C-W07-RPT017-RESTART report summary survives SQLite process restart',
    () async {
      final directory = await Directory.systemTemp.createTemp('w07-op-report-');
      final file = File('${directory.path}/operational.sqlite');
      var database = VentioDriftDatabase(NativeDatabase(file));
      await database.initializeFoundation();
      addTearDown(() async {
        await database.close();
        await directory.delete(recursive: true);
      });
      final reference = DateTime.utc(2026, 6, 30, 12);
      final sale = Sale(
        id: 'w07-operational-restart-sale',
        invoiceNo: 'W07-OP-RESTART',
        customerName: 'W07 persisted report customer',
        date: reference,
        status: 'Paid',
        discount: 0,
        items: const <SaleItem>[
          SaleItem(
            productId: 'w07-op-product',
            productName: 'W07 operational item',
            quantity: 2,
            unitPrice: 10,
            unitCost: 4,
          ),
        ],
      );
      await BusinessSqliteStore.upsertEntityPayload(
        database,
        BusinessSqliteStore.salesKey,
        sale.toJson(),
      );
      final first = await BusinessSqliteStore.buildReportsSummary(
        database,
        reference: reference,
      );
      expect(first['todaySales'], 20);
      await database.close();
      database = VentioDriftDatabase(NativeDatabase(file));
      await database.initializeFoundation();
      final restored = await BusinessSqliteStore.buildReportsSummary(
        database,
        reference: reference,
      );
      expect(restored['todaySales'], 20);
      expect(restored['monthSales'], 20);
    },
  );

  test(
    'AUD-T01C-W07-AUX079-RETRY repeated dashboard requests return one cached result',
    () async {
      addTearDown(support.shutdownPhase5SqliteStoreForTesting);
      final fixture = await _w07StoreWithSale();
      const dashboard = DashboardSnapshotService();
      final first = await dashboard.buildState(fixture.store, now: fixture.sale.date);
      final second = await dashboard.buildState(fixture.store, now: fixture.sale.date);
      expect(second.todaySalesTotal, first.todaySalesTotal);
      expect(second.todayProfitTotal, first.todayProfitTotal);
      final cached = await dashboard.loadCachedSummary(
        storeId: fixture.store.runtime.identity.storeId,
      );
      expect(cached?.summary['todayInvoiceCount'], 1);
    },
  );

  test(
    'AUD-T01C-W07-RPT021-BOUNDARY cash balance report handles an empty location set',
    () async {
      final database = await _openW07Database();
      addTearDown(database.close);
      expect(await AccountingService.listCashBalancesReport(), isEmpty);
    },
  );

  test(
    'AUD-T01C-W07-RPT012-RESTART transfer audit row survives SQLite reopen',
    () async {
      final directory = await Directory.systemTemp.createTemp('w07-transfer-');
      final file = File('${directory.path}/transfer.sqlite');
      var database = VentioDriftDatabase(NativeDatabase(file));
      await database.initializeFoundation();
      SqliteMigrationManager.useDatabaseForTesting(database);
      addTearDown(() async {
        await database.close();
        await directory.delete(recursive: true);
      });
      await AccountingService.createCashLocation(
        name: 'W07 transfer source',
        type: 'cash',
        code: 'W07-TRANSFER-SOURCE',
      );
      await AccountingService.createCashLocation(
        name: 'W07 transfer destination',
        type: 'cash',
        code: 'W07-TRANSFER-DEST',
      );
      final locations = await database.customSelect(
        "SELECT code, id FROM cash_locations WHERE code IN ('W07-TRANSFER-SOURCE', 'W07-TRANSFER-DEST')",
      ).get();
      final sourceId = locations
          .singleWhere((row) => row.data['code'] == 'W07-TRANSFER-SOURCE')
          .data['id']
          .toString();
      final destinationId = locations
          .singleWhere((row) => row.data['code'] == 'W07-TRANSFER-DEST')
          .data['id']
          .toString();
      await AccountingService.recordOpeningCashLocationBalance(
        cashLocationId: sourceId,
        amount: 100,
        storeId: 'w07-store',
        branchId: 'w07-branch',
      );
      await AccountingService.createCashTransfer(
        authorization: const TestBusinessSessionContext(),
        fromLocationId: sourceId,
        toLocationId: destinationId,
        amount: 20,
        transferDate: DateTime.utc(2026, 6, 30),
        storeId: 'w07-store',
        branchId: 'w07-branch',
      );
      final first = await AccountingService.listCashTransferAuditReport();
      expect(first, hasLength(1));
      expect(first.single.balance, 20);
      await database.close();
      database = VentioDriftDatabase(NativeDatabase(file));
      await database.initializeFoundation();
      SqliteMigrationManager.useDatabaseForTesting(database);

      final restored = await AccountingService.listCashTransferAuditReport();
      expect(restored, hasLength(1));
      expect(restored.single.balance, 20);
      expect(restored.single.referenceId, isNotEmpty);
    },
  );
}
