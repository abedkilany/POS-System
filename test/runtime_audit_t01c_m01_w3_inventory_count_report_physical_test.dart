// AUD-T01C-M01-W3-RPT016-PHYSICAL-READS-WRITES
import 'package:drift/drift.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/utils/currency_utils.dart';
import 'package:ventio/features/accounting/accounting_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'inventory count variance report displays fields from persisted count rows',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      const productId = 'm01-w3-rpt016-physical-product';
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: productId,
          code: 'M01-W3-RPT016-PHYSICAL',
          name: 'M01 W3 physical variance product',
          stock: 0,
          cost: 7,
        ),
      );
      final warehouse = await store.inventory.createWarehouse(
        name: 'M01 W3 physical variance warehouse',
        code: 'M01-W3-RPT016-PHYSICAL-WH',
      );
      await store.inventory.adjustStock(
        productId: productId,
        warehouseId: warehouse.id,
        quantityDelta: 5,
        reason: 'RPT-016 durable report fixture',
      );
      final session = await store.inventory.createInventoryCountSession(
        notes: 'RPT-016 durable variance fixture',
        warehouseId: warehouse.id,
        warehouseName: warehouse.name,
      );
      await store.inventory.countInventoryLine(
        sessionId: session.id,
        productId: productId,
        countedQty: 6,
      );
      await store.inventory.approveInventoryCount(session.id);

      final persisted = await SqliteMigrationManager.database!.customSelect(
        '''
        SELECT ic.id AS session_id, ic.count_no, ic.status,
               ic.journal_entry_id, l.product_id, l.product_name,
               l.system_qty_at_approval, l.counted_qty, l.difference_qty,
               l.unit_cost, l.difference_value, l.stock_movement_id
        FROM inventory_counts ic
        JOIN inventory_count_lines l ON l.inventory_count_id = ic.id
        WHERE ic.id = ? AND ic.deleted_at = ''
        ''',
        variables: <Variable<Object>>[Variable<String>(session.id)],
      ).getSingle();
      expect(persisted.read<String>('session_id'), session.id);
      expect(persisted.read<String>('count_no'), session.countNo);
      expect(persisted.read<String>('status'), 'approved');
      expect(persisted.read<String>('journal_entry_id'), isNotEmpty);
      expect(persisted.read<String>('product_id'), productId);
      expect(persisted.read<String>('product_name'),
          'M01 W3 physical variance product');
      expect(persisted.read<double>('system_qty_at_approval'), 5);
      expect(persisted.read<double>('counted_qty'), 6);
      expect(persisted.read<double>('difference_qty'), 1);
      expect(persisted.read<double>('unit_cost'), 7);
      expect(persisted.read<double>('difference_value'), 7);
      expect(persisted.read<String>('stock_movement_id'), isNotEmpty);

      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm01-w3-rpt016-physical-reader',
          fullName: 'M01 W3 physical variance reader',
          username: 'm01-w3-rpt016-physical-reader',
          roleId: 'm01-w3-rpt016-physical-reader-role',
          passwordHash: '',
          extraPermissions: <String>{AppPermission.accountingView},
        ),
        currentRole: 'M01 W3 physical variance reader',
        permissions: <String>{AppPermission.accountingView},
        rememberLogin: false,
      );
      await tester.pumpWidget(MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
        home: AccountingPage(store: store),
      ));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(AccountingPage)));
      await tester.tap(find.text('Financial reports').first);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.text(tr.text('inventory')).last);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final varianceSection = find.text('Inventory count variances');
      expect(varianceSection, findsOneWidget);
      await tester.tap(varianceSection);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      expect(find.text(session.countNo), findsOneWidget);
      expect(find.text('M01 W3 physical variance product'), findsOneWidget);
      expect(find.text('5.000'), findsOneWidget);
      expect(find.text('6.000'), findsOneWidget);
      expect(find.text('1.000'), findsOneWidget);
      expect(
        find.text(formatUsdReferenceAmount(7, store.runtime.profile)),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );
}
