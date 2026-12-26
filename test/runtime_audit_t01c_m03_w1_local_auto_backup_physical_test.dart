import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/local_auto_backup_service.dart';
import 'package:ventio/models/product.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('automatic backup writes an inspectable encrypted archive to disk',
      () async {
    final directory = await Directory.systemTemp.createTemp('m03-auto-physical-');
    addTearDown(() => directory.delete(recursive: true));
    final fixture = await M03Fixture.open();
    addTearDown(fixture.close);
    await fixture.store.catalog.addOrUpdateProduct(
      Product(
        id: 'm03-w1-auto-physical-product',
        code: 'M03-AUTO-PHYSICAL',
        name: 'Physical archive record',
        price: 19,
        cost: 6,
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

    expect(await artifact.exists(), isTrue);
    final archive = ZipDecoder().decodeBytes(await artifact.readAsBytes());
    final manifestFile = archive.findFile('manifest.json');
    final backupFile = archive.findFile('backup.json');
    expect(manifestFile, isNotNull);
    expect(backupFile, isNotNull);
    final manifest = jsonDecode(utf8.decode(manifestFile!.content as List<int>))
        as Map<String, dynamic>;
    expect(manifest['type'], 'local-auto-backup');
    expect(manifest['reason'], 'auto');
    expect(manifest['encrypted'], isTrue);
    expect(manifest['cipher'], 'aes-256-gcm');
    expect(utf8.decode(backupFile!.content as List<int>), isNotEmpty);
  });
}
