import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/sales/sales_page.dart';
import 'package:ventio/features/sales/serialized_quick_product_pages_writer.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

const _quickPagesKey = 'sale_quick_product_pages_v1';
const _activeSaleDraftKey = 'sale_active_draft_v1';

Widget _salesHost(AppStore store, {SerializedQuickProductPagesWriter? writer}) =>
    MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const [Locale('en'), Locale('ar')],
      home: SalesPage(store: store, quickProductPagesWriter: writer),
    );

List<Map<String, dynamic>> _storedPages(String raw) {
  final decoded = jsonDecode(raw);
  final rows = decoded is Map && decoded['version'] == 2
      ? decoded['pages'] as List<dynamic>
      : decoded as List<dynamic>;
  return rows
      .whereType<Map>()
      .map((row) => Map<String, dynamic>.from(row))
      .toList(growable: false);
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'AUD-T01C-A02-SAL014 two mounted editors reject a stale quick-grid revision',
    (tester) async {
      tester.view.physicalSize = const Size(2800, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      const initial =
          '[{"name":"Initial page","slots":[{"productId":null,"shortName":null}]}]';
      await LocalDatabaseService.setString(_quickPagesKey, initial);
      Future<String> readLayout() async =>
          (await SqliteMigrationManager.database!.customSelect(
            "SELECT value FROM settings WHERE key = '$_quickPagesKey'",
          ).getSingle()).read<String>('value');

      await tester.pumpWidget(MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const [Locale('en'), Locale('ar')],
        home: Row(children: [
          Expanded(child: SalesPage(store: store)),
          Expanded(child: SalesPage(store: store)),
        ]),
      ));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(SalesPage).first));

      Future<void> addPageAndSave(int editorIndex) async {
        final editor = find.byType(SalesPage).at(editorIndex);
        await tester.tap(find.descendant(
          of: editor,
          matching: find.widgetWithText(TextButton, tr.text('edit_layout')),
        ));
        await tester.pumpAndSettle(const Duration(milliseconds: 100));
        await tester.tap(find.descendant(
          of: editor,
          matching: find.widgetWithText(ActionChip, tr.text('page')),
        ));
        await tester.pumpAndSettle(const Duration(milliseconds: 100));
        await tester.tap(find.descendant(
          of: editor,
          matching: find.widgetWithText(FilledButton, tr.text('save')),
        ));
        await tester.pumpAndSettle(const Duration(milliseconds: 100));
      }

      await addPageAndSave(0);
      final winningRaw = await readLayout();
      expect(
        SerializedQuickProductPagesWriter.revisionFromStoredSnapshot(
            winningRaw),
        1,
      );
      expect(_storedPages(winningRaw), hasLength(2));

      // The second mounted editor loaded revision 0 before the first save.
      await addPageAndSave(1);
      final afterStaleSave = await readLayout();
      expect(afterStaleSave, winningRaw);
      expect(
        SerializedQuickProductPagesWriter.revisionFromStoredSnapshot(
            afterStaleSave),
        1,
      );
      expect(_storedPages(afterStaleSave), hasLength(2));
      expect(find.textContaining('changed in another editor'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'AUD-T01C-A02-SAL015 barcode lookup persists the active draft without posting business activity',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      const barcode = 'A02-SAL015-LOOKUP';
      final product = support
          .phase5Product(
            id: 'a02-sal015-barcode-product',
            code: 'A02-SAL015',
            name: 'Barcode draft probe',
            stock: 3,
          )
          .copyWith(barcode: barcode);
      await store.catalog.addOrUpdateProduct(product);
      await LocalDatabaseService.setString(
        _quickPagesKey,
        jsonEncode(<Map<String, Object?>>[
          <String, Object?>{
            'name': 'Audit favorites',
            'slots': <Map<String, Object?>>[
              <String, Object?>{
                'productId': product.id,
                'shortName': null,
              },
            ],
          },
        ]),
      );
      final db = SqliteMigrationManager.database!;
      Future<Map<String, List<Map<String, Object?>>>> postedRows() async => {
        for (final table in [
          'sales', 'sale_items', 'stock_movements', 'cash_ledger_transactions',
          'journal_entries', 'journal_lines',
        ])
          table: (await db.customSelect('SELECT * FROM $table ORDER BY rowid').get())
              .map((row) => row.data).toList(),
      };
      final before = await postedRows();

      final lookup =
          await LocalDatabaseService.findSaleBarcodeProductFromSqlite(barcode);
      expect(lookup?['product'], isA<Map>());
      final lookedUpProduct =
          Map<String, dynamic>.from(lookup!['product'] as Map);
      expect(lookedUpProduct['id'], product.id);
      expect(lookup['unitId'], product.effectiveSaleUnits.first.id);

      await tester.pumpWidget(_salesHost(store));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(SalesPage)));
      await tester.tap(find.byTooltip(tr.text('manual_input')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final barcodeField = find.byWidgetPredicate((widget) =>
          widget is TextField &&
          widget.decoration?.labelText == tr.text('scan_barcode'));
      await tester.enterText(barcodeField, barcode);
      await tester.tap(find.widgetWithText(FilledButton, tr.text('add_to_cart')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      final draftRow = await SqliteMigrationManager.database!.customSelect(
        'SELECT value FROM settings WHERE key = ?',
        variables: const <Variable<Object>>[
          Variable<String>(_activeSaleDraftKey),
        ],
      ).getSingle();
      final draft = jsonDecode(draftRow.read<String>('value'))
          as Map<String, dynamic>;
      final draftItems = draft['items'] as List<dynamic>;
      expect(draft['version'], 1);
      expect(draftItems, hasLength(1));
      final firstDraftLine = draftItems.single as Map;
      expect(firstDraftLine['productId'], product.id);
      expect(firstDraftLine['saleUnitId'], lookup['unitId']);
      expect(firstDraftLine['quantity'], 1);
      expect(find.text('${tr.text('items')}: 1'), findsOneWidget);

      await tester.tap(find.byTooltip(tr.text('search_product')).last);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final productSearchField = find.byWidgetPredicate((widget) =>
          widget is TextField &&
          widget.decoration?.labelText == tr.text('search_product'));
      await tester.enterText(productSearchField.last, product.name);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.textContaining('${product.name} —').last);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.pageBack();
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final afterSearchRow = await SqliteMigrationManager.database!.customSelect(
        'SELECT value FROM settings WHERE key = ?',
        variables: const <Variable<Object>>[
          Variable<String>(_activeSaleDraftKey),
        ],
      ).getSingle();
      final afterSearch =
          jsonDecode(afterSearchRow.read<String>('value')) as Map<String, dynamic>;
      expect((afterSearch['items'] as List<dynamic>).single['quantity'], 2);

      await tester.tap(find.text(product.name).first);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final afterQuickTileRow =
          await SqliteMigrationManager.database!.customSelect(
        'SELECT value FROM settings WHERE key = ?',
        variables: const <Variable<Object>>[
          Variable<String>(_activeSaleDraftKey),
        ],
      ).getSingle();
      final afterQuickTile = jsonDecode(afterQuickTileRow.read<String>('value'))
          as Map<String, dynamic>;
      expect((afterQuickTile['items'] as List<dynamic>).single['quantity'], 3);
      final finalLine = (afterQuickTile['items'] as List).single as Map;
      expect(finalLine['productId'], product.id);
      expect(finalLine['saleUnitId'], lookup['unitId']);
      expect(await postedRows(), before);
      expect(tester.takeException(), isNull);
    },
  );
}
