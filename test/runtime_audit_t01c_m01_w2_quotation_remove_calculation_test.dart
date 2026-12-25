import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/features/sales/quotations_page.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'removing a quotation draft item recalculates the displayed total',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: 'm01-w2-quotation-total',
          code: 'M01-W2-QUOTATION-TOTAL',
          name: 'M01 W2 quotation total item',
          stock: 0,
          price: 10,
          cost: 4,
        ),
      );
      await tester.pumpWidget(MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const [Locale('en'), Locale('ar')],
        home: QuotationsPage(store: store),
      ));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(QuotationsPage)));
      final before = store.commerce.saleQuotations.length;
      final beforeSql = (await SqliteMigrationManager.database!.customSelect(
        'SELECT COUNT(*) AS count FROM sale_quotations',
      ).getSingle()).read<int>('count');

      await tester.tap(find.byTooltip(tr.text('new_quotation')).first);
      await tester.pumpAndSettle();
      final addProduct = find.byWidgetPredicate(
        (widget) =>
            widget is DropdownButtonFormField<String> &&
            widget.decoration.labelText == tr.text('add_product'),
      );
      expect(addProduct, findsOneWidget);
      expect(find.byIcon(Icons.remove_circle_outline), findsNothing);
      final emptyDraftSave = find.widgetWithText(
        FilledButton,
        tr.text('save'),
      );
      expect(emptyDraftSave, findsOneWidget);
      expect(tester.widget<FilledButton>(emptyDraftSave).onPressed, isNull);
      await tester.tap(addProduct);
      await tester.pumpAndSettle();
      await tester.tap(find.text('M01 W2 quotation total item').last);
      await tester.pumpAndSettle();

      expect(find.text('1 x 10.00'), findsOneWidget);
      expect(find.text('${tr.text('total')}: 10.00 USD'), findsOneWidget);
      final removeItem = find.byIcon(Icons.remove_circle_outline);
      expect(removeItem, findsOneWidget);
      await tester.tap(removeItem);
      await tester.pumpAndSettle();

      expect(find.text('M01 W2 quotation total item'), findsNothing);
      expect(find.text('${tr.text('total')}: 0.00 USD'), findsOneWidget);
      final save = find.widgetWithText(FilledButton, tr.text('save'));
      expect(save, findsOneWidget);
      expect(tester.widget<FilledButton>(save).onPressed, isNull);
      expect(store.commerce.saleQuotations.length, before);
      final afterSql = (await SqliteMigrationManager.database!.customSelect(
        'SELECT COUNT(*) AS count FROM sale_quotations',
      ).getSingle()).read<int>('count');
      expect(afterSql, beforeSql);
    },
  );

  testWidgets(
    'removing a quotation draft line stays local until a quotation is saved',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: 'm01-w2-quotation-remove-replay',
          code: 'M01-W2-QUOTATION-REMOVE-REPLAY',
          name: 'M01 W2 quotation remove replay item',
          stock: 0,
          price: 10,
          cost: 4,
        ),
      );
      await tester.pumpWidget(MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const [Locale('en'), Locale('ar')],
        home: QuotationsPage(store: store),
      ));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(QuotationsPage)));
      final before = store.commerce.saleQuotations.length;
      final beforeSql = (await SqliteMigrationManager.database!.customSelect(
        'SELECT COUNT(*) AS count FROM sale_quotations',
      ).getSingle()).read<int>('count');

      Future<void> openDraftAndAddLine() async {
        await tester.tap(find.byTooltip(tr.text('new_quotation')).first);
        await tester.pumpAndSettle();
        final addProduct = find.byWidgetPredicate(
          (widget) =>
              widget is DropdownButtonFormField<String> &&
              widget.decoration.labelText == tr.text('add_product'),
        );
        expect(addProduct, findsOneWidget);
        await tester.tap(addProduct);
        await tester.pumpAndSettle();
        await tester.tap(find.text('M01 W2 quotation remove replay item').last);
        await tester.pumpAndSettle();
      }

      await openDraftAndAddLine();
      await tester.tap(find.byIcon(Icons.remove_circle_outline));
      await tester.pumpAndSettle();
      expect(find.text('M01 W2 quotation remove replay item'), findsNothing);
      expect(find.byIcon(Icons.remove_circle_outline), findsNothing);
      expect(find.text('${tr.text('total')}: 0.00 USD'), findsOneWidget);
      await tester.tap(find.text(tr.text('cancel')));
      await tester.pumpAndSettle();

      await openDraftAndAddLine();
      expect(find.text('M01 W2 quotation remove replay item'), findsOneWidget);
      expect(find.text('${tr.text('total')}: 10.00 USD'), findsOneWidget);
      expect(store.commerce.saleQuotations.length, before);
      final afterSql = (await SqliteMigrationManager.database!.customSelect(
        'SELECT COUNT(*) AS count FROM sale_quotations',
      ).getSingle()).read<int>('count');
      expect(afterSql, beforeSql);
    },
  );

  testWidgets(
    'replaying the same stale quotation remove callback leaves the line absent',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: 'm01-w2-quotation-remove-idempotent',
          code: 'M01-W2-QUOTATION-REMOVE-IDEMPOTENT',
          name: 'M01 W2 quotation remove idempotent item',
          stock: 0,
          price: 12,
          cost: 5,
        ),
      );
      await tester.pumpWidget(MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const [Locale('en'), Locale('ar')],
        home: QuotationsPage(store: store),
      ));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(QuotationsPage)));

      await tester.tap(find.byTooltip(tr.text('new_quotation')).first);
      await tester.pumpAndSettle();
      final addProduct = find.byWidgetPredicate(
        (widget) =>
            widget is DropdownButtonFormField<String> &&
            widget.decoration.labelText == tr.text('add_product'),
      );
      await tester.tap(addProduct);
      await tester.pumpAndSettle();
      await tester.tap(find.text('M01 W2 quotation remove idempotent item').last);
      await tester.pumpAndSettle();

      final removeButton = tester.widget<IconButton>(
        find.byIcon(Icons.remove_circle_outline),
      );
      final replayedRemove = removeButton.onPressed!;
      replayedRemove();
      replayedRemove();
      await tester.pumpAndSettle();

      expect(find.text('M01 W2 quotation remove idempotent item'), findsNothing);
      expect(find.byIcon(Icons.remove_circle_outline), findsNothing);
      expect(find.text('${tr.text('total')}: 0.00 USD'), findsOneWidget);
      expect(store.commerce.saleQuotations, isEmpty);
      final quotationRows = await SqliteMigrationManager.database!
          .customSelect('SELECT COUNT(*) AS count FROM sale_quotations')
          .getSingle();
      expect(quotationRows.read<int>('count'), 0);
    },
  );
}
