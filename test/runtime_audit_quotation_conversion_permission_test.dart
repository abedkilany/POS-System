import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/sale_item.dart';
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
    'quotation-only role cannot convert a quote into a sale',
    () async {
      final store = await support.readyPhase5SqliteStore();
      addTearDown(support.shutdownPhase5SqliteStoreForTesting);
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: 'audit-r28-product',
          code: 'AUD-R28',
          stock: 0,
        ),
      );
      final quotation = await store.commerce.createSaleQuotation(
        customerName: 'Audit quotation customer',
        items: const <SaleItem>[
          SaleItem(
            productId: 'audit-r28-product',
            productName: 'Coffee',
            quantity: 1,
            unitPrice: 10,
          ),
        ],
      );
      final salesBefore = store.commerce.sales.length;

      expect(
        await _authorize(store, SensitiveAction.rolesManage),
        isTrue,
      );
      await store.security.addOrUpdateRole(
        const UserRole(
          id: 'audit-r28-quotation-only',
          name: 'Quotation only',
          permissions: <String>{AppPermission.quotationsManage},
        ),
      );
      expect(
        await _authorize(store, SensitiveAction.usersManage),
        isTrue,
      );
      await store.security.addOrUpdateUser(
        const AppUser(
          id: 'audit-r28-user',
          fullName: 'Quotation clerk',
          username: 'audit_r28_user',
          passwordHash: '',
          roleId: 'audit-r28-quotation-only',
        ),
        password: 'AuditR28Pass123',
      );
      expect(
        await store.security.login('audit_r28_user', 'AuditR28Pass123'),
        isTrue,
      );

      await expectLater(
        store.commerce.convertSaleQuotationToSale(quotation.id),
        throwsStateError,
      );

      expect(store.commerce.sales, hasLength(salesBefore));
      expect(
        store.commerce.saleQuotations
            .singleWhere((item) => item.id == quotation.id)
            .status,
        'Draft',
      );
      final persisted = await SqliteMigrationManager.database!.customSelect(
        'SELECT status, converted_sale_id FROM sale_quotations WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(quotation.id)],
      ).getSingle();
      expect(persisted.read<String>('status'), 'Draft');
      expect(persisted.read<String>('converted_sale_id'), isEmpty);
    },
  );
}
