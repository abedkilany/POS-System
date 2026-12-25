import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/features/sales/quotations_page.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'reselecting a quotation product increments quantity and total',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: 'm01-w2-quotation-repeat',
          code: 'M01-W2-QUOTATION-REPEAT',
          name: 'M01 W2 quotation repeat item',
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
      final sqlBefore = (await SqliteMigrationManager.database!.customSelect(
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
      for (var count = 0; count < 2; count++) {
        await tester.tap(addProduct);
        await tester.pumpAndSettle();
        await tester.tap(find.text('M01 W2 quotation repeat item').last);
        await tester.pumpAndSettle();
        if (count == 0) {
          expect(find.text('1 x 10.00'), findsOneWidget);
          expect(find.text('${tr.text('total')}: 10.00 USD'), findsOneWidget);
        }
      }

      expect(find.text('2 x 10.00'), findsOneWidget);
      expect(find.text('${tr.text('total')}: 20.00 USD'), findsOneWidget);
      expect(store.commerce.saleQuotations.length, before);
      final sqlAfter = (await SqliteMigrationManager.database!.customSelect(
        'SELECT COUNT(*) AS count FROM sale_quotations',
      ).getSingle()).read<int>('count');
      expect(sqlAfter, sqlBefore);
    },
  );

  testWidgets(
    'quotation draft add and remove actions are unavailable without management permission',
    (tester) async {
      final store = await support.readyPhase5SqliteStore();
      const id = 'm01-w2-quotation-viewer';
      final grants = <AppPermission>{AppPermission.salesView};
      await store.security.applySessionUser(
        activeUser: AppUser(
          id: id,
          fullName: 'M01 W2 quotation viewer',
          username: id,
          roleId: 'm01-w2-quotation-viewer-role',
          passwordHash: '',
          extraPermissions: grants,
        ),
        currentRole: 'M01 W2 quotation viewer',
        permissions: grants,
        rememberLogin: false,
      );
      expect(store.security.canViewQuotations, isTrue);
      expect(store.security.canManageQuotations, isFalse);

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
      final newQuotation = find.byTooltip(tr.text('new_quotation'));
      expect(newQuotation, findsOneWidget);
      expect(tester.widget<IconButton>(newQuotation).onPressed, isNull);
      final newQuotationFab = find.widgetWithText(
        FloatingActionButton,
        tr.text('new_quotation'),
      );
      expect(newQuotationFab, findsOneWidget);
      expect(
        tester.widget<FloatingActionButton>(newQuotationFab).onPressed,
        isNull,
      );
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.byIcon(Icons.remove_circle_outline), findsNothing);
    },
  );
}
