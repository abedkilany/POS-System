import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/utils/currency_utils.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/features/reports/reports_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/sale_item.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  // AUD-T01C-M01-W2-AUX083-NORMAL
  // AUD-T01C-M01-W2-AUX083-PHYSICAL-READS-WRITES
  testWidgets(
    'AUD-T01C-M01-W2-AUX083-PERM reports viewer rebuilds the persisted summary through the report route',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      const productId = 'm01-w2-aux083-summary-product';
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: productId,
          code: 'M01-W2-AUX083-SUMMARY',
          name: 'M01 W2 report summary product',
          stock: 0,
          price: 17,
          cost: 6,
        ),
      );
      await store.commerce.createSale(
        customerName: 'M01 W2 report summary customer',
        paymentMethod: 'Cash',
        paymentStatus: 'paid',
        items: const <SaleItem>[
          SaleItem(
            productId: productId,
            productName: 'M01 W2 report summary product',
            quantity: 2,
            unitPrice: 17,
          ),
        ],
      );
      final database = SqliteMigrationManager.database!;
      await database.customStatement('DELETE FROM daily_metrics');
      const actorId = 'm01-w2-reports-view-only-summary-user';
      const grants = <AppPermission>{AppPermission.reportsView};
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: actorId,
          fullName: 'M01 W2 reports viewer',
          username: actorId,
          roleId: 'm01-w2-reports-view-only-summary-role',
          passwordHash: '',
        ),
        currentRole: 'M01 W2 reports viewer',
        permissions: grants,
        rememberLogin: false,
      );
      expect(store.security.canViewReports, isTrue);

      await tester.pumpWidget(MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const [Locale('en'), Locale('ar')],
        home: ReportsPage(store: store),
      ));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(ReportsPage)));
      expect(find.text(tr.text('no_access_reports')), findsNothing);
      expect(
        find.textContaining(formatUsdReferenceAmount(34, store.runtime.profile)),
        findsWidgets,
      );
      final persisted = await database.customSelect(
        'SELECT sales_total, sales_count FROM daily_metrics '
        'WHERE sales_total = 34 AND sales_count = 1',
      ).get();
      expect(persisted, hasLength(1));
    },
  );
}
