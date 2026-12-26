import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/purchases/purchases_page.dart';
import 'package:ventio/models/purchase_item.dart';
import 'package:ventio/models/supplier.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

const _productId = 'audit-w3-pur020-owner-product';
const _supplierId = 'audit-w3-pur020-owner-supplier';

Future<Map<String, Object?>> _purchaseHeader(String id) async {
  final row = await SqliteMigrationManager.database!.customSelect(
    'SELECT id, status, version, payment_status, paid_amount, supplier_id '
    'FROM purchases WHERE id = ?',
    variables: <Variable<Object>>[Variable<String>(id)],
  ).getSingle();
  return <String, Object?>{
    'id': row.read<String>('id'),
    'status': row.read<String>('status'),
    'version': row.read<int>('version'),
    'payment_status': row.read<String>('payment_status'),
    'paid_amount': row.read<double>('paid_amount'),
    'supplier_id': row.read<String>('supplier_id'),
  };
}

Future<Map<String, Object?>> _purchaseLine(String id) async {
  final row = await SqliteMigrationManager.database!.customSelect(
    'SELECT product_id, quantity, unit_cost FROM purchase_items '
    'WHERE purchase_id = ?',
    variables: <Variable<Object>>[Variable<String>(id)],
  ).getSingle();
  return <String, Object?>{
    'product_id': row.read<String>('product_id'),
    'quantity': row.read<double>('quantity'),
    'unit_cost': row.read<double>('unit_cost'),
  };
}

Widget _page(AppStore store) => MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
      home: PurchasesPage(store: store),
    );

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  // AUD-T01C-M01-W3-PUR020-NORMAL-OWNER-ROUTE.
  testWidgets(
    'owner detail route edits a received purchase and reposts stock and journal state',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      await store.catalog.addOrUpdateProduct(support.phase5Product(
        id: _productId,
        code: 'AUD-W3-PUR020-OWNER',
        name: 'PUR020 owner-route product',
        stock: 0,
        price: 20,
        cost: 6,
      ));
      await store.commerce.addOrUpdateSupplier(
        const Supplier(
          id: _supplierId,
          name: 'PUR020 owner-route supplier',
          phone: '',
          address: '',
          notes: '',
        ),
      );
      final purchase = await store.commerce.createPurchase(
        supplierId: _supplierId,
        supplierName: 'PUR020 owner-route supplier',
        items: const <PurchaseItem>[
          PurchaseItem(
            productId: _productId,
            productName: 'PUR020 owner-route product',
            quantity: 2,
            unitCost: 6,
          ),
        ],
        receiveNow: true,
        paymentStatus: 'credit',
        paymentMethod: 'Credit',
      );
      expect(purchase.isReceived, isTrue);
      final originalHeader = await _purchaseHeader(purchase.id);
      final originalLine = await _purchaseLine(purchase.id);
      final originalJournal = await SqliteMigrationManager.database!.customSelect(
        "SELECT id, status FROM journal_entries WHERE reference_type = 'purchase' "
        'AND reference_id = ? AND deleted_at = \'\'',
        variables: <Variable<Object>>[Variable<String>(purchase.id)],
      ).getSingle();
      expect(originalJournal.read<String>('status'), 'posted');

      await tester.pumpWidget(_page(store));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(PurchasesPage)));
      await tester.tap(find.textContaining(purchase.purchaseNo).first);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.text(tr.text('edit_purchase')).last);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.byTooltip(tr.text('edit')).last);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      await tester.enterText(
        find.widgetWithText(TextFormField, tr.text('quantity')).last,
        '3',
      );
      await tester.tap(find.text(tr.text('save')).last);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.text(tr.text('save')).last);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      if (find.text(tr.text('update_supplier_prices')).evaluate().isNotEmpty) {
        await tester.tap(find.text(tr.text('no')).last);
        await tester.pumpAndSettle(const Duration(milliseconds: 100));
      }

      final updatedHeader = await _purchaseHeader(purchase.id);
      final updatedLine = await _purchaseLine(purchase.id);
      expect(updatedHeader['status'], 'Received');
      expect(updatedHeader['version'], greaterThan(originalHeader['version'] as int));
      expect(updatedHeader['payment_status'], originalHeader['payment_status']);
      expect(updatedHeader['paid_amount'], originalHeader['paid_amount']);
      expect(updatedHeader['supplier_id'], _supplierId);
      expect(updatedLine['product_id'], _productId);
      expect(updatedLine['quantity'], 3);
      expect(updatedLine['unit_cost'], originalLine['unit_cost']);
      expect(await store.inventory.totalStockFromSqlite(_productId), 3);

      final movements = await SqliteMigrationManager.database!.customSelect(
        'SELECT movement_type, quantity FROM stock_movements '
        'WHERE reference_id = ? AND deleted_at = \'\' ORDER BY movement_date, id',
        variables: <Variable<Object>>[Variable<String>(purchase.id)],
      ).get();
      expect(movements.length, 3);
      expect(
        movements.fold<double>(
          0,
          (sum, row) => sum + row.read<double>('quantity'),
        ),
        3,
      );

      final originalState = await SqliteMigrationManager.database!.customSelect(
        'SELECT status, reversed_by_entry_id FROM journal_entries WHERE id = ?',
        variables: <Variable<Object>>[
          Variable<String>(originalJournal.read<String>('id')),
        ],
      ).getSingle();
      expect(originalState.read<String>('status'), 'reversed');
      final reversal = await SqliteMigrationManager.database!.customSelect(
        'SELECT id, status, reversed_entry_id FROM journal_entries '
        'WHERE id = ?',
        variables: <Variable<Object>>[
          Variable<String>(originalState.read<String>('reversed_by_entry_id')),
        ],
      ).getSingle();
      expect(reversal.read<String>('status'), 'posted');
      expect(reversal.read<String>('reversed_entry_id'),
          originalJournal.read<String>('id'));
      final replacement = await SqliteMigrationManager.database!.customSelect(
        "SELECT id, status FROM journal_entries WHERE reference_type = 'purchase' "
        'AND reference_id LIKE ? AND status = \'posted\' AND deleted_at = \'\'',
        variables: <Variable<Object>>[
          Variable<String>('${purchase.id}:purchase_edit:v%'),
        ],
      ).get();
      expect(replacement, hasLength(1));
    },
  );
}
