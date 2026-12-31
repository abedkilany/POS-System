import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/models/product.dart';
import 'package:ventio/models/sensitive_action.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('SYS-008 restore compensates for cleared product state', () async {
    final fixture = await M03Fixture.open();
    addTearDown(fixture.close);
    const productId = 'm03-factory-reset-reversal-product';
    await fixture.store.catalog.addOrUpdateProduct(
      Product(
        id: productId,
        name: 'M03 restorable product',
        code: 'M03-RESTORE-PREIMAGE',
        price: 28,
        cost: 11,
        stock: 6,
        category: 'M03 recovery',
      ),
    );
    final backup = await fixture.store.recovery.exportBackupJson();

    await fixture.store.recovery.factoryResetLocalDevice(
      enforcePermission: false,
      preserveAdminUsers: true,
    );
    expect(fixture.store.catalog.products, isEmpty);
    expect(
      await fixture.store.security.login('owner', M03Fixture.ownerPassword),
      isTrue,
    );
    expect(
      await fixture.store.security.authorizeSensitiveAction(
        action: SensitiveAction.backupRestore,
        password: M03Fixture.ownerPassword,
      ),
      isTrue,
    );

    await fixture.store.recovery.importBackupJson(
      backup,
      selectedSectionIds: const <String>{'products'},
    );

    final restored = fixture.store.catalog.products.single;
    expect(restored.id, productId);
    expect(restored.name, 'M03 restorable product');
    expect(restored.code, 'M03-RESTORE-PREIMAGE');
    expect(restored.price, 28);
    expect(restored.cost, 11);
    expect(restored.stock, 6);
    final durableProducts = await fixture.database.customSelect(
      'SELECT value FROM settings WHERE key = ?',
      variables: const <Variable<Object>>[
        Variable.withString('products_v4'),
      ],
    ).getSingle();
    final rows = jsonDecode(durableProducts.read<String>('value')) as List;
    expect(rows, hasLength(1));
    expect(rows.single['id'], productId);
    expect(rows.single['name'], 'M03 restorable product');
    expect(rows.single['stock'], 6);
  });
}
