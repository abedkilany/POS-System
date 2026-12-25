import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/password_hashing.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/product.dart';
import 'package:ventio/models/user_role.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  test('SYS-003 backup-export-only actor cannot import a backup', () async {
    final fixture = await M03Fixture.open();
    addTearDown(fixture.close);
    const currentProductId = 'm03-backup-permission-current';
    await fixture.store.catalog.addOrUpdateProduct(
      Product(
        id: currentProductId,
        name: 'Current M03 product',
        code: 'M03-CURRENT',
        price: 10,
        cost: 4,
        stock: 2,
        category: 'M03',
      ),
    );
    final backup = await fixture.store.recovery.exportBackupJson();
    final user = AppUser(
      id: 'm03-backup-export-only-import-denial',
      fullName: 'M03 Export Only',
      username: 'm03-export-only',
      passwordHash: await PasswordHashing.hashPassword('m03-valid-password'),
      roleId: 'm03-export-only',
    );
    await fixture.store.security.applySessionUser(
      activeUser: user,
      currentRole: user.roleId,
      permissions: const <String>{AppPermission.backupExport},
      rememberLogin: false,
    );
    expect(fixture.store.security.hasPermission(AppPermission.backupExport),
        isTrue);
    expect(fixture.store.security.hasPermission(AppPermission.backupRestore),
        isFalse);

    expect(
      await fixture.store.security.authorizeSensitiveAction(
        action: SensitiveAction.backupRestore,
        password: 'm03-valid-password',
      ),
      isTrue,
    );
    await expectLater(
      fixture.store.recovery.importBackupJson(
        backup,
        selectedSectionIds: const <String>{'products'},
      ),
      throwsA(isA<StateError>()),
    );

    final products = fixture.store.catalog.allProductsForDiagnostics;
    expect(products.map((product) => product.id), contains(currentProductId));
    expect(products.singleWhere((product) => product.id == currentProductId).name,
        'Current M03 product');
    final durable = await fixture.database
        .customSelect(
          "SELECT value FROM local_key_values WHERE key = 'products_v4'",
        )
        .getSingle();
    final durableProducts =
        (jsonDecode(durable.read<String>('value')) as List).cast<Map>();
    expect(
      durableProducts.singleWhere((row) => row['id'] == currentProductId)['name'],
      'Current M03 product',
    );
  });
}
