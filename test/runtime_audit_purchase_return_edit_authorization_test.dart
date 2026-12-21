import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/purchase_item.dart';
import 'package:ventio/models/sensitive_action.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Future<bool> _authorize(AppStore store, String action) {
  return store.security.authorizeSensitiveAction(
    action: action,
    password: 'OwnerPass123',
  );
}

void main() {
  test(
    'purchase return edit without a fresh reverse grant has no effect',
    () async {
      final store = await support.readyPhase5SqliteStore();
      addTearDown(support.shutdownPhase5SqliteStoreForTesting);
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: 'audit-r31-product',
          code: 'AUD-R31',
          stock: 0,
        ),
      );
      final purchase = await store.commerce.createPurchase(
        supplierId: 'audit-r31-supplier',
        supplierName: 'Audit supplier',
        receiveNow: true,
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        items: const <PurchaseItem>[
          PurchaseItem(
            productId: 'audit-r31-product',
            productName: 'Coffee',
            quantity: 3,
            unitCost: 4,
          ),
        ],
      );
      expect(
        await _authorize(store, SensitiveAction.purchaseReverse),
        isTrue,
      );
      await store.commerce.returnPurchase(
        purchase.id,
        reason: 'R31 authorization fixture',
      );
      final returned = store.commerce.purchases.singleWhere(
        (item) =>
            item.documentType == 'purchase_return' &&
            item.sourcePurchaseId == purchase.id,
      );

      expect(
        await _authorize(store, SensitiveAction.rolesManage),
        isTrue,
      );
      await store.security.addOrUpdateRole(
        const UserRole(
          id: 'audit-r31-purchase-editor',
          name: 'Purchase editor',
          permissions: <String>{
            AppPermission.purchasesManage,
            AppPermission.purchasesCancel,
          },
        ),
      );
      expect(
        await _authorize(store, SensitiveAction.usersManage),
        isTrue,
      );
      await store.security.addOrUpdateUser(
        const AppUser(
          id: 'audit-r31-user',
          fullName: 'Purchase editor',
          username: 'audit_r31_user',
          passwordHash: '',
          roleId: 'audit-r31-purchase-editor',
        ),
        password: 'AuditR31Pass123',
      );
      expect(
        await store.security.login('audit_r31_user', 'AuditR31Pass123'),
        isTrue,
      );

      await expectLater(
        store.commerce.editPurchaseReturn(
          purchaseId: returned.id,
          expectedVersion: returned.version,
          supplierId: returned.supplierId,
          supplierName: returned.supplierName,
          items: returned.items,
        ),
        throwsStateError,
      );

      final persisted = await SqliteMigrationManager.database!.customSelect(
        'SELECT status, version FROM purchases WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(returned.id)],
      ).getSingle();
      expect(persisted.read<String>('status'), returned.status);
      expect(persisted.read<int>('version'), returned.version);
    },
  );
}
