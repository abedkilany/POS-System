import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/local_auto_backup_service.dart';
import 'package:ventio/features/maintenance/disaster_recovery_service_io.dart';
import 'package:ventio/models/product.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('M03 backup verification reports the file-derived version and time',
      () async {
    final directory = await Directory.systemTemp.createTemp(
      'm03-backup-verification-calculation-',
    );
    addTearDown(() => directory.delete(recursive: true));
    final fixture = await M03Fixture.open();
    addTearDown(fixture.close);
    await fixture.store.catalog.addOrUpdateProduct(
      Product(
        id: 'm03-backup-calculation-product',
        code: 'M03-BACKUP-CALC',
        name: 'Backup calculation fixture',
        price: 17,
        cost: 6,
        stock: 0,
        category: 'M03 backup calculation',
      ),
    );
    await LocalAutoBackupService.saveSettings(
      LocalAutoBackupSettings(
        enabled: true,
        locationPath: directory.path,
        dailyCount: 2,
        weeklyCount: 2,
        monthlyCount: 2,
      ),
    );

    final created =
        await DisasterRecoveryService(fixture.store).createVerifiedCheckpoint();
    expect(created.ok, isTrue);
    final archive = await File(created.path).readAsBytes();
    final encryptedJson =
        fixture.store.recovery.extractBackupJsonFromLocalBackupArchiveBytes(
      archive,
    );
    final backupJson = fixture.store.recovery.decryptBackupJson(
      encryptedJson,
      fixture.store.runtime.identity.recoveryKey,
    );
    final expectedSummary =
        fixture.store.recovery.validateBackupJson(backupJson).summary!;
    expect(expectedSummary.productsCount, 1);

    final verified =
        await DisasterRecoveryService(fixture.store).verifyLatestBackup();
    expect(verified.ok, isTrue);
    expect(verified.path, created.path);
    expect(verified.backupVersion, expectedSummary.version);
    expect(verified.generatedAt, expectedSummary.generatedAt);
  });
}
