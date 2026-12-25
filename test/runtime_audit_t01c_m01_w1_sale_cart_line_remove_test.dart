import 'package:drift/drift.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/utils/currency_utils.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/sales/sales_page.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Widget _wrapSalesPage(Widget child) => MaterialApp(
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

Future<Map<String, int>> _durableMutationCounts() async {
  final row = await SqliteMigrationManager.database!.customSelect(
    '''
      SELECT
        (SELECT COUNT(*) FROM sales) AS sales_count,
        (SELECT COUNT(*) FROM sale_items) AS sale_items_count,
        (SELECT COUNT(*) FROM stock_movements) AS stock_movements_count,
        (SELECT COUNT(*) FROM sync_events) AS sync_events_count
    ''',
  ).getSingle();
  return <String, int>{
    'sales': row.read<int>('sales_count'),
    'sale_items': row.read<int>('sale_items_count'),
    'stock_movements': row.read<int>('stock_movements_count'),
    'sync_events': row.read<int>('sync_events_count'),
  };
}

String _totalValue(WidgetTester tester, String label) {
  final row = find.ancestor(
    of: find.text(label),
    matching: find.byType(Row),
  );
  final texts = find.descendant(of: row.first, matching: find.byType(Text));
  return tester.widget<Text>(texts.last).data!;
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'removing a sale cart line updates draft totals without durable posting',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = (await tester.runAsync(() async {
        final ready = await support.readyPhase5SqliteStore();
        await ready.catalog.addOrUpdateProduct(
          support.phase5Product(
            id: 'm01-w1-sale-line-remove-product',
            code: 'M01-W1-REMOVE-LINE',
            name: 'M01 W1 removable sale line',
            stock: 6,
            price: 12,
            cost: 5,
          ).copyWith(barcode: '211444000031'),
        );
        return ready;
      }))!;

      await tester.pumpWidget(_wrapSalesPage(SalesPage(store: store)));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(SalesPage)));
      final scanner = find.byWidgetPredicate(
        (widget) =>
            widget is TextField &&
            widget.decoration?.labelText == tr.text('scan_barcode'),
      );
      expect(scanner, findsOneWidget);
      await tester.enterText(scanner, '211444000031');
      await tester.runAsync(
        () => tester.testTextInput.receiveAction(TextInputAction.done),
      );
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      final quantity = find.byKey(
        const ValueKey('cart_quantity_m01-w1-sale-line-remove-product_pcs_1'),
      );
      expect(quantity, findsOneWidget);
      final currency = store.runtime.profile.defaultSaleInvoiceCurrency;
      final expectedSubtotal = formatCurrency(
        12,
        currency: currency,
        profile: store.runtime.profile,
      );
      final emptyTotal = formatCurrency(
        0,
        currency: currency,
        profile: store.runtime.profile,
      );
      expect(_totalValue(tester, tr.text('subtotal')), expectedSubtotal);
      final totalBefore = _totalValue(tester, tr.text('total'));
      expect(totalBefore, isNot(emptyTotal));
      final persistedBefore = await tester.runAsync(_durableMutationCounts);

      final delete = find.byTooltip(tr.text('delete'));
      expect(delete, findsOneWidget);
      await tester.tap(delete);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      expect(find.text('${tr.text('items')}: 0'), findsOneWidget);
      expect(quantity, findsNothing);
      expect(
        _totalValue(tester, tr.text('subtotal')),
        formatCurrency(0, currency: currency, profile: store.runtime.profile),
      );
      expect(
        _totalValue(tester, tr.text('total')),
        emptyTotal,
      );
      final persistedAfter = await tester.runAsync(_durableMutationCounts);
      expect(persistedBefore, isNotNull);
      expect(persistedAfter, persistedBefore);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'a stale sale-line index is ignored after its draft line is removed',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = (await tester.runAsync(() async {
        final ready = await support.readyPhase5SqliteStore();
        await ready.catalog.addOrUpdateProduct(
          support.phase5Product(
            id: 'm01-w1-sale-line-stale-index-product',
            code: 'M01-W1-STALE-INDEX',
            name: 'M01 W1 stale index product',
            stock: 6,
            price: 12,
            cost: 5,
          ).copyWith(barcode: '211444000032'),
        );
        return ready;
      }))!;

      await tester.pumpWidget(_wrapSalesPage(SalesPage(store: store)));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(SalesPage)));
      final scanner = find.byWidgetPredicate(
        (widget) =>
            widget is TextField &&
            widget.decoration?.labelText == tr.text('scan_barcode'),
      );
      await tester.enterText(scanner, '211444000032');
      await tester.runAsync(
        () => tester.testTextInput.receiveAction(TextInputAction.done),
      );
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      final quantity = find.byKey(
        const ValueKey(
          'cart_quantity_m01-w1-sale-line-stale-index-product_pcs_1',
        ),
      );
      expect(quantity, findsOneWidget);
      final persistedBefore = await tester.runAsync(_durableMutationCounts);
      final delete = find.byTooltip(tr.text('delete'));
      expect(delete, findsOneWidget);
      final onPressed = tester.widget<IconButton>(delete).onPressed;
      expect(onPressed, isNotNull);

      // The captured line index becomes invalid after the first removal.
      onPressed!();
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(quantity, findsNothing);
      expect(find.text('${tr.text('items')}: 0'), findsOneWidget);
      onPressed();
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      expect(find.text('${tr.text('items')}: 0'), findsOneWidget);
      expect(await tester.runAsync(_durableMutationCounts), persistedBefore);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'removed sale cart line remains absent after SQLite reopen',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final store = (await tester.runAsync(() async {
        final ready = await support.readyPhase5SqliteStore();
        await ready.catalog.addOrUpdateProduct(
          support.phase5Product(
            id: 'm01-w1-sale-line-restart-product',
            code: 'M01-W1-REMOVE-RESTART',
            name: 'M01 W1 restart sale line',
            stock: 6,
            price: 12,
            cost: 5,
          ).copyWith(barcode: '211444000033'),
        );
        return ready;
      }))!;

      await tester.pumpWidget(_wrapSalesPage(SalesPage(store: store)));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(SalesPage)));
      final scanner = find.byWidgetPredicate(
        (widget) =>
            widget is TextField &&
            widget.decoration?.labelText == tr.text('scan_barcode'),
      );
      await tester.enterText(scanner, '211444000033');
      await tester.runAsync(
        () => tester.testTextInput.receiveAction(TextInputAction.done),
      );
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final quantity = find.byKey(
        const ValueKey('cart_quantity_m01-w1-sale-line-restart-product_pcs_1'),
      );
      expect(quantity, findsOneWidget);
      await tester.tap(find.byTooltip(tr.text('delete')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.text('${tr.text('items')}: 0'), findsOneWidget);
      final beforeRestart = await tester.runAsync(_durableMutationCounts);
      expect(beforeRestart, isNotNull);
      final stableBeforeRestart = beforeRestart!;
      expect(stableBeforeRestart['sales'], 0);
      expect(stableBeforeRestart['sale_items'], 0);
      expect(stableBeforeRestart['stock_movements'], 0);

      await tester.pumpWidget(const SizedBox.shrink());
      final reopened = await tester.runAsync(() async {
        await support.shutdownPhase5SqliteStoreForTesting();
        final foundation =
            await SqliteMigrationManager.initializeFromExistingSqliteIfValidated();
        expect(foundation.sqliteFoundationReady, isTrue);
        final reopenedDatabase = SqliteMigrationManager.database!;
        await LocalDatabaseService.useSqliteDatabaseForTesting(reopenedDatabase);
        await LocalDatabaseService.initialize();
        final next = AppStore();
        addTearDown(() async {
          await next.runtime.prepareForShutdown();
          next.dispose();
        });
        await next.runtime.initialize();
        return next;
      });
      expect(reopened, isNotNull);
      final restartedStore = reopened!;
      await tester.pumpWidget(_wrapSalesPage(SalesPage(store: restartedStore)));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final reopenedTr =
          AppLocalizations.of(tester.element(find.byType(SalesPage)));
      expect(find.text('${reopenedTr.text('items')}: 0'), findsOneWidget);
      expect(
        _totalValue(
          tester,
          reopenedTr.text('total'),
        ),
        formatCurrency(
          0,
          currency: restartedStore.runtime.profile.defaultSaleInvoiceCurrency,
          profile: restartedStore.runtime.profile,
        ),
      );
      final afterRestart = await tester.runAsync(_durableMutationCounts);
      expect(afterRestart, stableBeforeRestart);
      expect(tester.takeException(), isNull);
    },
  );
}
