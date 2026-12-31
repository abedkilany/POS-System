import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';
import 'package:ventio/core/storage/sqlite/physical_recovery_archive.dart';
import 'package:ventio/core/storage/sqlite/windows_rollback_preparation.dart';

void main() {
  test('AUX-034 pre-update physical checkpoint and prior release are scoped to one prepared rollback kit', () async {
    final root = await Directory.systemTemp.createTemp('r18-update-checkpoint-');
    final source = File(p.join(root.path, 'ventio.sqlite'));
    final oldInstaller = File(p.join(root.path, 'controlled-fixture.exe'));
    final manifest = File(p.join(root.path, 'trusted-fixture.json'));
    final db = sqlite3.open(source.path);
    try {
      db.execute('CREATE TABLE business (id TEXT PRIMARY KEY, value TEXT)');
      db.execute("INSERT INTO business VALUES ('p1', 'before')");
      db.userVersion = 34;
      final oldBytes = [1, 2, 3, 4];
      await oldInstaller.writeAsBytes(oldBytes);
      final oldHash = sha256.convert(oldBytes).toString();
      final reference = {
        'channel': 'stable', 'version': '1.0.63', 'build': 63,
        'windows': {'sha256': oldHash, 'size': oldBytes.length},
      };
      await manifest.writeAsString(jsonEncode(reference));
      final checkpoint = await PhysicalRecoveryArchive.capture(
          source: source, vault: Directory(p.join(root.path, 'vault')),
          operation: 'windows-before-installer', appVersion: '1.0.63+63',
          context: {'targetVersion':'1.0.64','targetBuild':64,
            'targetSha256':sha256.convert([5,6,7]).toString(),'targetSize':3});
      db.execute("UPDATE business SET value='after' WHERE id='p1'");
      final output = Directory(p.join(root.path, 'output'));
      Future<Directory> prepare() => WindowsRollbackPreparation.prepare(
          checkpoint: checkpoint, previousInstaller: oldInstaller,
          trustedPreviousManifest: manifest, outputRoot: output);
      await manifest.writeAsString(jsonEncode({...reference, 'build':62}));
      await expectLater(prepare(), throwsStateError);
      await manifest.writeAsString(jsonEncode(reference));
      final kit = await prepare();
      expect(await File(p.join(kit.path,'previous-installer.exe')).readAsBytes(), oldBytes);
      final recovered = sqlite3.open(p.join(kit.path,'ventio-recovered.sqlite'), mode: OpenMode.readOnly);
      try {
        expect(recovered.userVersion, 34);
        expect(recovered.select('SELECT value FROM business').single['value'], 'before');
        expect(db.select('SELECT value FROM business').single['value'], 'after');
      } finally {
        recovered.dispose();
      }
      await oldInstaller.writeAsBytes([1,2,3,5]);
      await expectLater(prepare(), throwsStateError);
    } finally {
      db.dispose();
      await root.delete(recursive: true);
    }
  });
}
