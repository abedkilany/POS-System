// T02 targeted integration: 3fa838fe84e0af48290198e40b2f5515c8792a79
// Original witness: test/runtime_audit_t01c_m01_w2_quotation_repeat_calculation_test.dart
// Only the ledger-routed test registrations are retained; runtime NOT_RUN.
import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/features/sales/quotations_page.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);




  testWidgets(
    'AUD-T01C-M01-W2-QUO005-RESTART repeated quotation line survives SQLite reopen',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      const productId = 'm01-w2-quotation-restart';
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: productId,
          code: 'M01-W2-QUOTATION-RESTART',
          name: 'M01 W2 quotation restart item',
          stock: 0,
          price: 11,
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
      for (var i = 0; i < 2; i++) {
        await tester.tap(addProduct);
        await tester.pumpAndSettle();
        await tester.tap(find.text('M01 W2 quotation restart item').last);
        await tester.pumpAndSettle();
      }
      expect(find.text('2 x 11.00'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, tr.text('save')));
      await tester.pumpAndSettle();

      final savedQuotation = store.commerce.saleQuotations.single;
      final quotationId = savedQuotation.id;
      expect(savedQuotation.total, 22);
      await tester.pumpWidget(const SizedBox.shrink());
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
      await reopened.commerce.ensureQuotationsLoaded();

      final restored = reopened.commerce.saleQuotations
          .singleWhere((quotation) => quotation.id == quotationId);
      expect(restored.items, hasLength(1));
      expect(restored.items.single.productId, productId);
      expect(restored.items.single.quantity, 2);
      expect(restored.items.single.lineTotal, 22);
      final persistedLine = await reopenedDatabase.customSelect(
        'SELECT quantity, unit_price FROM sale_quotation_items '
        'WHERE sale_quotation_id = ? AND product_id = ?',
        variables: <Variable<Object>>[
          Variable<String>(quotationId),
          const Variable<String>(productId),
        ],
      ).getSingle();
      expect((persistedLine.read<num>('quantity')).toDouble(), 2);
      expect((persistedLine.read<num>('unit_price')).toDouble(), 11);

      await tester.pumpWidget(MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const [Locale('en'), Locale('ar')],
        home: QuotationsPage(store: reopened),
      ));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final reopenedTr =
          AppLocalizations.of(tester.element(find.byType(QuotationsPage)));
      expect(
        find.textContaining('1 ${reopenedTr.text('items')} • 22.00 USD'),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'AUD-T01C-M01-W2-QUO006-RESTART removing an unsaved line leaves no draft after SQLite reopen',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: 'm01-w2-quotation-remove-restart',
          code: 'M01-W2-QUOTATION-REMOVE-RESTART',
          name: 'M01 W2 quotation remove restart item',
          stock: 0,
          price: 9,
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
      await tester.tap(find.byTooltip(tr.text('new_quotation')).first);
      await tester.pumpAndSettle();
      final addProduct = find.byWidgetPredicate(
        (widget) =>
            widget is DropdownButtonFormField<String> &&
            widget.decoration.labelText == tr.text('add_product'),
      );
      await tester.tap(addProduct);
      await tester.pumpAndSettle();
      await tester.tap(find.text('M01 W2 quotation remove restart item').last);
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.remove_circle_outline));
      await tester.pumpAndSettle();
      expect(find.text('${tr.text('total')}: 0.00 USD'), findsOneWidget);
      final save = find.widgetWithText(FilledButton, tr.text('save'));
      expect(tester.widget<FilledButton>(save).onPressed, isNull);
      expect(store.commerce.saleQuotations, isEmpty);
      expect(
        (await SqliteMigrationManager.database!.customSelect(
          'SELECT COUNT(*) AS count FROM sale_quotations',
        ).getSingle()).read<int>('count'),
        0,
      );

      await tester.pumpWidget(const SizedBox.shrink());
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
      await reopened.commerce.ensureQuotationsLoaded();
      expect(reopened.commerce.saleQuotations, isEmpty);
      expect(
        (await reopenedDatabase.customSelect(
          'SELECT COUNT(*) AS count FROM sale_quotations',
        ).getSingle()).read<int>('count'),
        0,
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
        home: QuotationsPage(store: reopened),
      ));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final reopenedTr =
          AppLocalizations.of(tester.element(find.byType(QuotationsPage)));
      await tester.tap(find.byTooltip(reopenedTr.text('new_quotation')).first);
      await tester.pumpAndSettle();
      expect(find.text('M01 W2 quotation remove restart item'), findsNothing);
      expect(find.text('${reopenedTr.text('total')}: 0.00 USD'), findsOneWidget);
    },
  );
}
