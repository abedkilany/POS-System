import 'dart:io';
import 'dart:isolate';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../app_brand.dart';
import 'physical_recovery_archive.dart';

QueryExecutor openVentioSqliteConnection() {
  return LazyDatabase(() async {
    final file =
        File(p.join(await getVentioSqliteDirectoryPath(), 'ventio.sqlite'));
    return openVentioNativeDatabase(file);
  });
}

final String _flutterTestDatabaseNamespace =
    '${pid}_${Isolate.current.hashCode}_${DateTime.now().microsecondsSinceEpoch}';

Future<String> getVentioSqliteDirectoryPath() async {
  // Flutter tests must never open the user's real Ventio database. Each test
  // suite runs in its own Dart isolate, while multiple suites can share the
  // same OS process. A PID-only directory therefore lets independent Drift
  // databases open the same ventio.sqlite and causes cross-suite locks/races.
  // Keep one stable namespace per isolate so a suite can reopen its own DB,
  // while different suites are physically isolated from each other.
  if (Platform.environment['FLUTTER_TEST'] == 'true') {
    final testDir = Directory(
      p.join(
        Directory.systemTemp.path,
        'ventio_flutter_test_$_flutterTestDatabaseNamespace',
      ),
    );
    await testDir.create(recursive: true);
    return testDir.path;
  }

  if (Platform.isWindows) {
    final appData = Platform.environment['APPDATA'];
    if (appData != null && appData.trim().isNotEmpty) {
      final dir = Directory(p.join(appData, 'ventio'));
      await dir.create(recursive: true);
      return dir.path;
    }
  }

  final appSupportDir = await getApplicationSupportDirectory();
  final dir = Directory(p.join(appSupportDir.path, 'ventio'));
  await dir.create(recursive: true);
  return dir.path;
}

/// Called before Drift can trigger onCreate/onUpgrade or initializeFoundation.
/// Explicit file injection allows the same boundary to be checked in fixtures.
Future<QueryExecutor> openVentioNativeDatabase(File file) async {
  await file.parent.create(recursive: true);
  if (await file.exists() && await file.length() > 0) {
    await PhysicalRecoveryArchive.capture(
      source: file,
      vault: Directory(p.join(file.parent.path, 'migration-recovery')),
      operation: 'foundation-before-initialization',
      appVersion: AppBrand.version,
    );
  }
  return NativeDatabase.createInBackground(file);
}

/// Startup and installer paths call this before their first scoped mutation.
Future<String> captureNativeRecoveryCheckpoint(
    String operation, {required String sourcePath, Map<String, Object?> context = const {}}) async {
  if (sourcePath.trim().isEmpty) throw StateError('No physical SQLite database.');
  final source = File(sourcePath).absolute;
  final root = source.parent.path;
  final folder = await PhysicalRecoveryArchive.capture(
    source: source,
    vault: Directory(p.join(root, 'migration-recovery')),
    operation: operation,
    appVersion: AppBrand.version,
    context: context,
  );
  return folder.path;
}
