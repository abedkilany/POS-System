import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/local_auto_backup_service.dart';
import 'package:ventio/models/product.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('local auto archive payload is accepted by the Recovery domain',
      () async {
    final directory = await Directory.systemTemp.createTemp('m03-auto-recovery-');
    addTearDown(() => directory.delete(recursive: true));
    final fixture = await M03Fixture.open();
    addTearDown(fixture.close);
    const productId = 'm03-w1-auto-recovery-product';
    await fixture.store.catalog.addOrUpdateProduct(
      Product(
        id: productId,
        code: 'M03-AUTO-RECOVERY',
        name: 'Recovery boundary item',
        price: 23,
        cost: 9,
        stock: 0,
        category: 'M03 automatic backup',
      ),
    );
    final settings = LocalAutoBackupSettings(
      enabled: true,
      locationPath: directory.path,
      dailyCount: 7,
      weeklyCount: 4,
      monthlyCount: 3,
    );
    final artifact = await LocalAutoBackupService.createBackupNow(
      fixture.store,
      settings: settings,
      reason: 'auto',
    );

    final encrypted = fixture.store.recovery
        .extractBackupJsonFromLocalBackupArchiveBytes(
      await artifact.readAsBytes(),
    );
    final decrypted = fixture.store.recovery.decryptBackupJson(
      encrypted,
      fixture.store.runtime.identity.recoveryKey,
    );
    final validation = fixture.store.recovery.validateBackupJson(decrypted);
    final decoded = jsonDecode(decrypted) as Map<String, dynamic>;
    final products = decoded['products'] as List<dynamic>;

    expect(validation.isValid, isTrue);
    expect(products.any((row) => row['id'] == productId), isTrue);
  });
}
