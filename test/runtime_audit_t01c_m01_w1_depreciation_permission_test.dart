import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/accounting/accounting_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  late AppStore store;

  setUp(() async {
    store = await support.readyPhase5SqliteStore();
    final assetAccount = await AccountingService.createAccount(
      code: 'M01W1DEP001',
      name: 'M01 W1 permission test equipment',
      type: 'asset',
      normalBalance: 'debit',
      subtype: 'fixed_equipment',
    );
    await AccountingService.createFixedAsset(
      code: 'M01-W1-DEP-PERM',
      name: 'M01 W1 restricted depreciation asset',
      category: 'equipment',
      acquisitionDate: DateTime.utc(2026, 1, 1),
      purchaseValue: 120,
      usefulLifeMonths: 12,
      assetAccountId: assetAccount.id,
      paymentAccountId: 'acc_cash',
      storeId: store.runtime.identity.storeId,
      branchId: store.runtime.identity.branchId,
    );
    await store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'm01-w1-accounting-reader',
        fullName: 'M01 W1 accounting reader',
        username: 'm01-w1-accounting-reader',
        passwordHash: '',
        roleId: 'm01-w1-accounting-reader-role',
        extraPermissions: <String>{AppPermission.accountingView},
      ),
      currentRole: 'M01 W1 accounting reader',
      permissions: const <String>{AppPermission.accountingView},
      rememberLogin: false,
    );
  });

  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'ACC-018 depreciation control is unavailable to an accounting reader',
    (tester) async {
      await tester.pumpWidget(MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const [Locale('en'), Locale('ar')],
        home: AccountingPage(store: store),
      ));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.text('Accounting operations'));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(AccountingPage)));
      final fixedAssets = find.text(tr.text('fixed_assets'));
      await tester.ensureVisible(fixedAssets);
      await tester.tap(fixedAssets);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      expect(store.security.hasPermission(AppPermission.accountingView), isTrue);
      expect(store.security.canManageAccounting, isFalse);
      expect(find.text('M01 W1 restricted depreciation asset'), findsOneWidget);
      expect(find.text(tr.text('depreciate')), findsNothing);
    },
  );

  test(
    'ACC-018 sync delta omits the persisted fixed asset depreciation rows',
    () async {
      await store.sync.ensureLoaded();
      await LocalDatabaseService.setString(
        'phase8_accounting_sync_cursor_v1',
        DateTime.utc(2000).toIso8601String(),
      );

      final posted = await AccountingService.runDepreciationForAsset(
        assetId: (await AccountingService.listFixedAssets())
            .singleWhere(
                (asset) => asset.name == 'M01 W1 restricted depreciation asset')
            .id,
        throughDate: DateTime.utc(2026, 6, 30),
      );
      expect(posted, greaterThan(0));

      await store.sync.recordPhase8AccountingMutationForSync();
      final delta = store.sync.changes
          .where((change) => change.entityType == 'cash_accounting_delta')
          .last;
      final collections = delta.payload['collections'] as Map;

      // This records the current delivery gap: depreciation creates durable
      // fixed_asset_depreciation and journal rows, but the delta has no
      // fixed asset/depreciation collection for a receiving device to apply.
      expect(collections.containsKey('fixedAssets'), isFalse);
      expect(collections.containsKey('fixedAssetDepreciation'), isFalse);
      expect(collections['journalEntries'], isNotEmpty);
    },
  );
}
