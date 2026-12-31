import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/models/product.dart';
import 'package:ventio/models/sensitive_action.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('overlapping selected product imports leave one complete product set',
      () async {
    final fixture = await M03Fixture.open();
    addTearDown(fixture.close);
    await fixture.store.catalog.addOrUpdateProduct(
      Product(
        id: 'm03-w1-selected-import-product',
        code: 'M03-SELECTED-IMPORT',
        name: 'Backup source',
        price: 10,
        cost: 4,
        stock: 0,
        category: 'M03 selected import',
      ),
    );
    final base = jsonDecode(await fixture.store.recovery.exportBackupJson())
        as Map<String, dynamic>;
    Map<String, dynamic> backupWithName(String name, String timestamp) {
      final copy = Map<String, dynamic>.from(base);
      final products = (copy['products'] as List<dynamic>)
          .map((row) => Map<String, dynamic>.from(row as Map))
          .toList();
      products.single['name'] = name;
      products.single['updatedAt'] = timestamp;
      copy['products'] = products;
      return copy;
    }

    final firstBackup = jsonEncode(backupWithName(
      'Concurrent import A',
      '2035-01-01T00:00:00.000Z',
    ));
    final secondBackup = jsonEncode(backupWithName(
      'Concurrent import B',
      '2036-01-01T00:00:00.000Z',
    ));
    for (var index = 0; index < 2; index += 1) {
      expect(
        await fixture.store.security.authorizeSensitiveAction(
          action: SensitiveAction.backupRestore,
          password: M03Fixture.ownerPassword,
        ),
        isTrue,
      );
    }

    await Future.wait(<Future<void>>[
      fixture.store.recovery.importBackupJson(
        firstBackup,
        selectedSectionIds: const <String>{'products'},
      ),
      fixture.store.recovery.importBackupJson(
        secondBackup,
        selectedSectionIds: const <String>{'products'},
      ),
    ]);

    expect(fixture.store.catalog.products, hasLength(1));
    expect(
      <String>{'Concurrent import A', 'Concurrent import B'},
      contains(fixture.store.catalog.products.single.name),
    );
    final persisted = await fixture.database.customSelect(
      "SELECT value FROM settings WHERE key = 'products_v4'",
    ).getSingle();
    final rows = jsonDecode(persisted.read<String>('value')) as List<dynamic>;
    expect(rows, hasLength(1));
    expect(rows.single['name'], fixture.store.catalog.products.single.name);
  });
}
