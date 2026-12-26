import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/features/sales/delivery_notes_page.dart';
import 'package:ventio/models/product.dart';
import 'package:ventio/models/sale_item.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  // AUD-T01C-M01-W3-DLV003-PHYSICAL-READS-WRITES
  testWidgets(
    'delivery note delete confirmation soft-deletes its persisted note and preserves linked sale',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final setup = (await tester.runAsync(() async {
        final store = await support.readyPhase5SqliteStore();
        await store.catalog.addOrUpdateProduct(Product(
          id: 'm01-w3-dlv003-physical-product',
          code: 'W3-DLV003-PHYSICAL',
          name: 'Delivery delete audit item',
          price: 11,
          cost: 4,
          stock: 8,
          category: 'Audit',
        ));
        final sale = await store.commerce.createSale(
          customerName: 'Delivery delete audit customer',
          paymentMethod: 'Cash',
          paymentStatus: 'paid',
          items: const <SaleItem>[
            SaleItem(
              productId: 'm01-w3-dlv003-physical-product',
              productName: 'Delivery delete audit item',
              unitPrice: 11,
              quantity: 2,
              unitName: 'pcs',
            ),
          ],
        );
        final note = await store.commerce.createDeliveryNoteFromSale(sale.id);
        await store.security.applySessionUser(
          activeUser: store.security.activeUser!,
          currentRole: 'M01 W3 delivery manager',
          permissions: <String>{AppPermission.deliveryNotesManage},
          rememberLogin: false,
        );
        return (store: store, saleId: sale.id, note: note);
      }))!;

      final before = await tester.runAsync(() async {
        return SqliteMigrationManager.database!.customSelect(
          'SELECT sale_id, deleted_at FROM delivery_notes WHERE id = ?',
          variables: <Variable<Object>>[
            Variable<String>(setup.note.id),
          ],
        ).getSingle();
      });
      expect(before!.read<String>('sale_id'), setup.saleId);
      expect(before.read<String>('deleted_at'), '');

      await tester.pumpWidget(MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
        home: DeliveryNotesPage(store: setup.store),
      ));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.text(setup.note.deliveryNo));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.text('Delete').last);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.text('Delete').last);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      final after = await tester.runAsync(() async {
        return SqliteMigrationManager.database!.customSelect(
          'SELECT sale_id, deleted_at FROM delivery_notes WHERE id = ?',
          variables: <Variable<Object>>[
            Variable<String>(setup.note.id),
          ],
        ).getSingle();
      });
      expect(after!.read<String>('sale_id'), setup.saleId);
      expect(after.read<String>('deleted_at'), isNotEmpty);
      expect(tester.takeException(), isNull);
    },
  );
}
