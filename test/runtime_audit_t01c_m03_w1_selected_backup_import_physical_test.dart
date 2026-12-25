import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/models/product.dart';
import 'package:ventio/models/sensitive_action.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('selected backup import reads a physical file and persists products',
      () async {
    final source = await M03Fixture.open();
    await source.store.catalog.addOrUpdateProduct(
      Product(
        id: 'm03-w1-physical-import-product',
        code: 'M03-PHYSICAL-IMPORT',
        name: 'Physical backup product',
        price: 19,
        cost: 7,
        stock: 4,
        category: 'M03 physical import',
      ),
    );
    final directory = await Directory.systemTemp.createTemp(
      'm03-w1-physical-import-',
    );
    addTearDown(() async {
      await source.close();
      if (await directory.exists()) await directory.delete(recursive: true);
    });
    final backupFile = File('${directory.path}/selected-backup.json');
    await backupFile.writeAsString(
      await source.store.recovery.exportBackupJson(),
    );
    final backupFromDisk = await backupFile.readAsString();

    final target = await M03Fixture.open();
    addTearDown(target.close);
    expect(
      await target.store.security.authorizeSensitiveAction(
        action: SensitiveAction.backupRestore,
        password: M03Fixture.ownerPassword,
      ),
      isTrue,
    );
    await target.store.recovery.importBackupJson(
      backupFromDisk,
      selectedSectionIds: const <String>{'products'},
    );

    final restored = target.store.catalog.products.singleWhere(
      (product) => product.id == 'm03-w1-physical-import-product',
    );
    expect(restored.name, 'Physical backup product');
    expect(restored.price, 19);
    final persisted = await target.database.customSelect(
      "SELECT value FROM settings WHERE key = 'products_v4'",
    ).getSingle();
    final persistedProducts =
        jsonDecode(persisted.read<String>('value')) as List<dynamic>;
    final durable = persistedProducts.singleWhere(
      (row) => row['id'] == 'm03-w1-physical-import-product',
    );
    expect(durable['name'], 'Physical backup product');
    expect(durable['price'], 19);
  });
}
