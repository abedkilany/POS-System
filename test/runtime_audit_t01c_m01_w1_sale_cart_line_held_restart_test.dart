import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/sales/sales_page.dart';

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
    'removed cart line stays absent when remaining held cart is restored after SQLite reopen',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: 'm01-w1-cart-held-removed',
          code: 'M01-W1-CART-REMOVED',
          name: 'M01 W1 Removed Cart Product',
          stock: 5,
          price: 14,
          cost: 6,
        ),
      );
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: 'm01-w1-cart-held-kept',
          code: 'M01-W1-CART-KEPT',
          name: 'M01 W1 Kept Cart Product',
          stock: 5,
          price: 17,
          cost: 7,
        ),
      );

      await tester.pumpWidget(_salesApp(store));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.text('M01 W1 Removed Cart Product').first);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.text('M01 W1 Kept Cart Product').first);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      final tr = AppLocalizations.of(tester.element(find.byType(SalesPage)));
      expect(find.byTooltip(tr.text('delete')), findsNWidgets(2));
      await tester.tap(find.byTooltip(tr.text('delete')).first);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.byTooltip(tr.text('delete')), findsOneWidget);

      await tester.tap(find.text(tr.text('hold')).first);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.enterText(find.byType(TextField).last, 'W1 held cart restart');
      await tester.tap(find.widgetWithText(FilledButton, tr.text('hold')).last);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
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
      final restore = find.text('${reopenedTr.text('restore')} (1)');
      expect(restore, findsOneWidget);
      await tester.tap(restore);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.text('W1 held cart restart'));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      expect(find.byTooltip(reopenedTr.text('delete')), findsOneWidget);
      expect(find.text('M01 W1 Removed Cart Product'), findsOneWidget);
      expect(find.text('M01 W1 Kept Cart Product'), findsNWidgets(2));
    },
  );
}
