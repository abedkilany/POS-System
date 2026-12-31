import 'dart:async';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/src/callback.dart';
import 'package:printing/src/interface.dart';
import 'package:printing/src/output_type.dart';
import 'package:printing/src/printer.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/features/purchases/purchases_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/purchase_item.dart';
import 'package:ventio/models/supplier.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

class _GatedPurchasePrintPlatform extends PrintingPlatform {
  _GatedPurchasePrintPlatform(this.release);

  final Completer<void> release;
  final names = <String>[];

  @override
  Future<bool> layoutPdf(
    Printer? printer,
    LayoutCallback onLayout,
    String name,
    PdfPageFormat format,
    bool dynamicLayout,
    bool usePrinterSettings,
    OutputType outputType,
    bool forceCustomPrintPaper,
    bool windowsModernDialog,
  ) async {
    names.add(name);
    await release.future;
    await onLayout(format);
    return true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('Only gated purchase print dispatch is observed.');
}

Future<List<Map<String, Object?>>> _rows(
  dynamic database,
  String sql,
  List<Variable<Object>> variables,
) async => (await database.customSelect(sql, variables: variables).get())
    .map((row) => Map<String, Object?>.from(row.data))
    .toList(growable: false);

Future<Map<String, List<Map<String, Object?>>>> _purchaseSnapshot(
  dynamic database,
  String purchaseId,
) async {
  final id = <Variable<Object>>[Variable<String>(purchaseId)];
  return <String, List<Map<String, Object?>>>{
    'purchases': await _rows(
      database,
      'SELECT * FROM purchases WHERE id = ?',
      id,
    ),
    'purchase_items': await _rows(
      database,
      'SELECT * FROM purchase_items WHERE purchase_id = ? ORDER BY line_no, id',
      id,
    ),
    'stock_movements': await _rows(
      database,
      'SELECT * FROM stock_movements WHERE reference_id = ? ORDER BY id',
      id,
    ),
    'journal_entries': await _rows(
      database,
      'SELECT * FROM journal_entries WHERE reference_id = ? ORDER BY id',
      id,
    ),
    'journal_lines': await _rows(
      database,
      '''
        SELECT jl.* FROM journal_lines jl
        JOIN journal_entries je ON je.id = jl.entry_id
        WHERE je.reference_id = ? ORDER BY je.id, jl.line_no, jl.id
      ''',
      id,
    ),
    'account_transactions': await _rows(
      database,
      'SELECT * FROM account_transactions WHERE reference_id = ? ORDER BY id',
      id,
    ),
    'cash_ledger': await _rows(
      database,
      'SELECT * FROM cash_ledger_transactions WHERE reference_id = ? ORDER BY id',
      id,
    ),
    'audit': await _rows(
      database,
      'SELECT * FROM audit_logs WHERE entity_id = ? ORDER BY created_at, id',
      id,
    ),
    'sync_events': await _rows(
      database,
      'SELECT * FROM sync_events WHERE entity_id = ? ORDER BY id',
      id,
    ),
  };
}

void main() {
  testWidgets(
    'AUD-T01C-M01-W3-PUR014-CONCURRENCY: overlapping purchase prints dispatch two independent invoice requests',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      addTearDown(() async {
        await store.runtime.prepareForShutdown();
        store.dispose();
      });
      const productId = 'm01-w3-pur014-concurrent-print-product';
      const supplierId = 'm01-w3-pur014-concurrent-print-supplier';
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: productId,
          code: 'M01-W3-PUR014-CONCURRENT-PRINT',
          name: 'M01 W3 concurrent purchase print item',
          stock: 0,
          price: 15,
          cost: 8,
        ),
      );
      await store.commerce.addOrUpdateSupplier(
        const Supplier(
          id: supplierId,
          name: 'M01 W3 concurrent purchase print supplier',
          phone: '',
          address: '',
          notes: '',
        ),
      );
      final purchase = await store.commerce.createPurchase(
        supplierId: supplierId,
        supplierName: 'M01 W3 concurrent purchase print supplier',
        items: const <PurchaseItem>[
          PurchaseItem(
            productId: productId,
            productName: 'M01 W3 concurrent purchase print item',
            quantity: 3,
            unitCost: 8,
          ),
        ],
        receiveNow: true,
        paymentStatus: 'credit',
        paymentMethod: 'Credit',
      );
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm01-w3-pur014-print-operator',
          fullName: 'M01 W3 Purchase Print Operator',
          username: 'm01-w3-pur014-print-operator',
          roleId: 'm01-w3-pur014-print-operator-role',
          passwordHash: '',
        ),
        currentRole: 'M01 W3 Purchase Print Operator',
        permissions: const <AppPermission>{
          AppPermission.purchasesView,
          AppPermission.purchasesPrint,
        },
        rememberLogin: false,
      );

      final database = SqliteMigrationManager.database!;
      final before = await _purchaseSnapshot(database, purchase.id);
      final release = Completer<void>();
      final observer = _GatedPurchasePrintPlatform(release);
      final previous = PrintingPlatform.instance;
      PrintingPlatform.instance = observer;
      addTearDown(() => PrintingPlatform.instance = previous);

      await tester.pumpWidget(MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
        home: PurchasesPage(store: store),
      ));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final purchaseRow = find.textContaining(purchase.purchaseNo).first;
      await tester.tap(purchaseRow);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(PurchasesPage)));
      final printButton = find.text(tr.text('print_invoice')).last;
      expect(printButton, findsOneWidget);

      await tester.tap(printButton);
      await tester.tap(printButton);
      for (var attempt = 0; attempt < 40 && observer.names.length < 2; attempt += 1) {
        await tester.pump(const Duration(milliseconds: 25));
      }
      expect(observer.names, <String>[purchase.purchaseNo, purchase.purchaseNo]);
      expect(await _purchaseSnapshot(database, purchase.id), before);

      release.complete();
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(tester.takeException(), isNull);
      expect(await _purchaseSnapshot(database, purchase.id), before);
    },
  );
}
