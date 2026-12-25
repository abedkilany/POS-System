import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/sales/sales_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Widget _salesApp(AppStore store) => MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const [Locale('en'), Locale('ar')],
      home: Scaffold(body: SalesPage(store: store)),
    );

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'removed sale cart line remains absent after SQLite reopen',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final store = await support.readyPhase5SqliteStore();
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: 'm01-w1-cart-restart-product',
          code: 'M01-W1-CART-RESTART',
          name: 'M01 W1 Cart Restart Product',
          stock: 5,
          price: 14,
          cost: 6,
        ),
      );

      await tester.pumpWidget(_salesApp(store));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(SalesPage)));
      await tester.tap(find.text('M01 W1 Cart Restart Product').first);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.byTooltip(tr.text('delete')), findsOneWidget);
      await tester.tap(find.byTooltip(tr.text('delete')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.byTooltip(tr.text('delete')), findsNothing);
      expect(find.text(tr.text('invoice_empty')), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await store.runtime.prepareForShutdown();
      store.dispose();
      await support.shutdownPhase5SqliteStoreForTesting();
      final foundation =
          await SqliteMigrationManager.initializeFromExistingSqliteIfValidated();
      expect(foundation.sqliteFoundationReady, isTrue);
      final reopenedDatabase = SqliteMigrationManager.database!;
      await LocalDatabaseService.useSqliteDatabaseForTesting(reopenedDatabase);
      await LocalDatabaseService.initialize();
      final reopened = AppStore();
      addTearDown(() async {
        await reopened.runtime.prepareForShutdown();
        reopened.dispose();
      });
      await reopened.runtime.initialize();

      await tester.pumpWidget(_salesApp(reopened));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final reopenedTr =
          AppLocalizations.of(tester.element(find.byType(SalesPage)));
      expect(find.byTooltip(reopenedTr.text('delete')), findsNothing);
      expect(find.text(reopenedTr.text('invoice_empty')), findsOneWidget);
    },
  );

  testWidgets(
    'SAL-017.permissions sales-view-only actor cannot remove a draft cart line',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final store = await support.readyPhase5SqliteStore();
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: 'm01-w1-cart-permission-product',
          code: 'M01-W1-CART-PERMISSION',
          name: 'M01 W1 Cart Permission Product',
          stock: 5,
          price: 14,
          cost: 6,
        ),
      );

      await tester.pumpWidget(_salesApp(store));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.text('M01 W1 Cart Permission Product').first);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(SalesPage)));
      final delete = find.byTooltip(tr.text('delete'));
      expect(delete, findsOneWidget);
      expect(tester.widget<IconButton>(delete).onPressed, isNotNull);

      const actorId = 'm01-w1-cart-view-only-actor';
      final viewOnly = <String>{AppPermission.salesView};
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: actorId,
          fullName: 'M01 W1 Cart View Only',
          username: actorId,
          passwordHash: '',
          roleId: 'm01-w1-cart-view-only-role',
          extraPermissions: <String>{AppPermission.salesView},
        ),
        currentRole: 'M01 W1 Cart View Only',
        permissions: viewOnly,
        rememberLogin: false,
      );
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(store.security.canViewSales, isTrue);
      expect(store.security.canSell, isFalse);
      expect(tester.widget<IconButton>(delete).onPressed, isNull);
      expect(find.byTooltip(tr.text('delete')), findsOneWidget);
      await tester.tap(delete);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.text(tr.text('invoice_empty')), findsNothing);
      expect(find.byTooltip(tr.text('delete')), findsOneWidget);
    },
  );
}
