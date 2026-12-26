import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/purchases/purchases_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/purchase_item.dart';
import 'package:ventio/models/sensitive_action.dart';
import 'package:ventio/models/supplier.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

const _productId = 'audit-w3-pur020-product';
const _supplierId = 'audit-w3-pur020-supplier';

Future<Map<String, Object?>> _purchaseSnapshot(String purchaseId) async {
  final purchase = await SqliteMigrationManager.database!.customSelect(
    'SELECT status, version, paid_amount FROM purchases WHERE id = ?',
    variables: <Variable<Object>>[Variable<String>(purchaseId)],
  ).getSingle();
  final line = await SqliteMigrationManager.database!.customSelect(
    'SELECT product_id, quantity, unit_cost FROM purchase_items WHERE purchase_id = ?',
    variables: <Variable<Object>>[Variable<String>(purchaseId)],
  ).getSingle();
  return <String, Object?>{
    'status': purchase.read<String>('status'),
    'version': purchase.read<int>('version'),
    'paid_amount': purchase.read<double>('paid_amount'),
    'product_id': line.read<String>('product_id'),
    'quantity': line.read<double>('quantity'),
    'unit_cost': line.read<double>('unit_cost'),
  };
}

Future<void> _mountPurchasesPage(WidgetTester tester, AppStore store) async {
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
}

void main() {
  // AUD-T01C-M01-W3-PUR020-PERM: received-purchase edit permission boundary.
  testWidgets(
    'received purchase edit is available to owner and hidden from view-only actor',
    (tester) async {
      final store = await support.readyPhase5SqliteStore();
      addTearDown(support.shutdownPhase5SqliteStoreForTesting);
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: _productId,
          code: 'AUD-W3-PUR020',
          stock: 0,
          cost: 8,
        ),
      );
      await store.commerce.addOrUpdateSupplier(
        const Supplier(
          id: _supplierId,
          name: 'PUR020 supplier',
          phone: '',
          address: '',
          notes: '',
        ),
      );
      final purchase = await store.commerce.createPurchase(
        supplierId: _supplierId,
        supplierName: 'PUR020 supplier',
        items: const <PurchaseItem>[
          PurchaseItem(
            productId: _productId,
            productName: 'PUR020 product',
            quantity: 3,
            unitCost: 8,
          ),
        ],
        receiveNow: true,
        paymentStatus: 'credit',
        paymentMethod: 'Credit',
      );
      expect(purchase.isReceived, isTrue);

      expect(
        await store.security.authorizeSensitiveAction(
          action: SensitiveAction.rolesManage,
          password: 'OwnerPass123',
        ),
        isTrue,
      );
      await store.security.addOrUpdateRole(
        const UserRole(
          id: 'audit-w3-pur020-view-role',
          name: 'PUR020 purchase viewer',
          permissions: <String>{AppPermission.purchasesView},
        ),
      );
      expect(
        await store.security.authorizeSensitiveAction(
          action: SensitiveAction.usersManage,
          password: 'OwnerPass123',
        ),
        isTrue,
      );
      await store.security.addOrUpdateUser(
        const AppUser(
          id: 'audit-w3-pur020-view-user',
          fullName: 'PUR020 purchase viewer',
          username: 'audit_w3_pur020_viewer',
          passwordHash: '',
          roleId: 'audit-w3-pur020-view-role',
        ),
        password: 'AuditW3Pur020View123',
      );

      final before = await _purchaseSnapshot(purchase.id);
      expect(before['status'], 'Received');
      expect(before['product_id'], _productId);
      expect(before['quantity'], 3);
      expect(before['unit_cost'], 8);
      expect(
        await store.security.login(
          'audit_w3_pur020_viewer',
          'AuditW3Pur020View123',
        ),
        isTrue,
      );
      expect(store.security.canManagePurchases, isFalse);
      await _mountPurchasesPage(tester, store);
      final restrictedTr =
          AppLocalizations.of(tester.element(find.byType(PurchasesPage)));
      await tester.tap(find.textContaining(purchase.purchaseNo).first);
      await tester.pumpAndSettle();
      expect(find.text(restrictedTr.text('edit_purchase')), findsNothing);
      expect(await _purchaseSnapshot(purchase.id), before);

      expect(await store.security.login('owner', 'OwnerPass123'), isTrue);
      expect(store.security.canManagePurchases, isTrue);
      await _mountPurchasesPage(tester, store);
      final ownerTr =
          AppLocalizations.of(tester.element(find.byType(PurchasesPage)));
      await tester.tap(find.textContaining(purchase.purchaseNo).first);
      await tester.pumpAndSettle();
      expect(find.text(ownerTr.text('edit_purchase')), findsOneWidget);
      expect(await _purchaseSnapshot(purchase.id), before);
    },
  );
}
