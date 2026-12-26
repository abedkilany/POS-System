import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/invoice_pdf_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/settings/settings_page.dart';
import 'package:ventio/models/sale.dart';
import 'package:ventio/models/sale_item.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  late AppStore store;

  setUp(() async {
    store = await support.readyPhase5SqliteStore();
  });

  tearDown(() async {
    await support.shutdownPhase5SqliteStoreForTesting();
  });

  testWidgets(
    'AUD-T01C-M02-W2-SET-004-X-01 legal settings update invoice document output',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 1100);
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
        home: Scaffold(
          body: SettingsPage(
            store: store,
            themeMode: ThemeMode.light,
            onLocaleChanged: (_) {},
            onThemeModeChanged: (_) {},
          ),
        ),
      ));
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(tester.element(find.byType(SettingsPage)));

      final invoice = Sale(
        id: 'w2-set-004-invoice',
        invoiceNo: 'INV-W2-SET-004',
        customerName: 'W2 legal profile customer',
        date: DateTime(2026, 2, 1),
        status: 'Paid',
        discount: 0,
        items: const <SaleItem>[
          SaleItem(
            productId: 'w2-set-004-product',
            productName: 'Legal profile test product',
            unitPrice: 19,
            quantity: 1,
          ),
        ],
      );
      final beforePdf = await InvoicePdfService.buildInvoicePdf(
        sale: invoice,
        profile: store.runtime.profile,
      );

      final legalEditButton = find.widgetWithText(
        FilledButton,
        tr.text('edit'),
      ).at(1);
      await tester.scrollUntilVisible(
        legalEditButton,
        250,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(legalEditButton);
      await tester.pumpAndSettle();
      final vatField = find.byWidgetPredicate(
        (widget) => widget is TextField &&
            widget.decoration?.labelText == tr.text('vat_number'),
      );
      expect(vatField, findsOneWidget);
      await tester.enterText(vatField, 'VAT-W2-SET-004-REVISION');
      await tester.tap(find.widgetWithText(FilledButton, tr.text('save')));
      await tester.pumpAndSettle();

      expect(store.runtime.profile.vatNumber, 'VAT-W2-SET-004-REVISION');
      final durableProfileRow = await SqliteMigrationManager.database!
          .customSelect(
        "SELECT value FROM settings WHERE key = 'store_profile_v5'",
      ).getSingle();
      final durableProfile =
          jsonDecode(durableProfileRow.read<String>('value'))
              as Map<String, dynamic>;
      expect(durableProfile['vatNumber'], 'VAT-W2-SET-004-REVISION');

      final afterPdf = await InvoicePdfService.buildInvoicePdf(
        sale: invoice,
        profile: store.runtime.profile,
      );
      expect(afterPdf, isNot(equals(beforePdf)));
      expect(ascii.decode(afterPdf.take(5).toList()), '%PDF-');
    },
  );
}
