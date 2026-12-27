import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/models/product.dart';
import 'package:ventio/models/sensitive_action.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

Future<void> _authorizeRestore(M03Fixture fixture) async {
  expect(
    await fixture.store.security.authorizeSensitiveAction(
      action: SensitiveAction.backupRestore,
      password: M03Fixture.ownerPassword,
    ),
    isTrue,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('replaying the same selected-products restore keeps one durable row',
      () async {
    final fixture = await M03Fixture.open();
    addTearDown(fixture.close);
    await fixture.store.catalog.addOrUpdateProduct(
      Product(
        id: 'm03-w1-selected-import-retry-product',
        code: 'M03-SELECTED-RETRY',
        name: 'Backup value',
        price: 17,
        cost: 6,
        stock: 0,
        category: 'M03 selected retry',
      ),
    );
    final backup = await fixture.store.recovery.exportBackupJson();
    await fixture.store.catalog.addOrUpdateProduct(
      Product(
        id: 'm03-w1-selected-import-retry-product',
        code: 'M03-SELECTED-RETRY',
        name: 'Live value',
        price: 17,
        cost: 6,
        stock: 0,
        category: 'M03 selected retry',
      ),
    );

    await _authorizeRestore(fixture);
    await fixture.store.recovery.importBackupJson(
      backup,
      selectedSectionIds: const <String>{'products'},
    );
    await _authorizeRestore(fixture);
    await fixture.store.recovery.importBackupJson(
      backup,
      selectedSectionIds: const <String>{'products'},
    );

    expect(fixture.store.catalog.products, hasLength(1));
    expect(fixture.store.catalog.products.single.name, 'Backup value');
    final persisted = await fixture.database.customSelect(
      "SELECT value FROM settings WHERE key = 'products_v4'",
    ).getSingle();
    final rows = jsonDecode(persisted.read<String>('value')) as List<dynamic>;
    expect(rows, hasLength(1));
    expect(rows.single['id'], 'm03-w1-selected-import-retry-product');
    expect(rows.single['name'], 'Backup value');
  });
}
