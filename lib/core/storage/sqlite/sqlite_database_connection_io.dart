import 'dart:io';
import 'dart:isolate';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart' as raw;

import '../../app_brand.dart';
import 'physical_recovery_archive.dart';
import 'foundation_recovery_fingerprint.dart';

QueryExecutor openVentioSqliteConnection() {
  return LazyDatabase(() async {
    final file =
        File(p.join(await getVentioSqliteDirectoryPath(), 'ventio.sqlite'));
    await file.parent.create(recursive: true);
    await _holdApplicationDatabaseLock(file);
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
  if (await file.exists() && await file.length() > 0 && await _needsFoundationCapture(file)) {
    final checkpoint = await PhysicalRecoveryArchive.capture(
      source: file,
      vault: Directory(p.join(file.parent.path, 'migration-recovery')),
      operation: 'foundation-before-initialization',
      appVersion: AppBrand.version,
    );
    _pendingFoundationReceipts[_foundationReceiptKey(file.path)] = p.basename(checkpoint.path);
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

/// Each production process takes an advisory exclusive lock on the same
/// per-user database directory. Hold the handle for the process lifetime:
/// reopening Drift in that process reuses the lock. External database tools
/// must be closed; this guards concurrent Ventio starts, not arbitrary tools.
final _applicationLocks = <String, Future<RandomAccessFile>>{};
Future<void> _holdApplicationDatabaseLock(File file) async {
  final path = p.join(file.parent.path, '.ventio-db.lock');
  final key = p.normalize(p.absolute(path));
  try {
    await _applicationLocks.putIfAbsent(key, () async {
      final handle = await File(path).open(mode: FileMode.append);
      try {
        await handle.lock(FileLock.exclusive);
        return handle;
      } catch (_) {
        await handle.close();
        throw StateError('Another Ventio process is using this database.');
      }
    });
  } catch (_) {
    _applicationLocks.remove(key);
    rethrow;
  }
}

Future<bool> _needsFoundationCapture(File file) async {
  final db = raw.sqlite3.open(file.path, mode: raw.OpenMode.readOnly);
  try {
    db.execute('PRAGMA busy_timeout=5000');
    db.execute('BEGIN');
    if (db.userVersion != ventioFoundationSchemaVersion) return true;
    final marker = db.select('SELECT value FROM migration_meta WHERE key=?',
        [FoundationRecoveryFingerprint.metaKey]);
    if (marker.length != 1) return true;
    final current = await FoundationRecoveryFingerprint.calculate((query) async =>
        db.select(query).map((r) => Map<String,Object?>.from(r)).toList());
    return marker.single['value'] != current;
  } catch (_) {
    // Missing or unfamiliar columns/metadata must result in a checkpoint.
    return true;
  } finally {
    db.dispose();
  }
}

// The archive is attached to the same native open's completed foundation.
// If the process stops before completion, its still-valid archive remains
// unlinked and the next open checks the pre-state again.
final _pendingFoundationReceipts = <String,String>{};
String _foundationReceiptKey(String path) {
  final normalized = p.normalize(p.absolute(path));
  return Platform.isWindows ? normalized.toLowerCase() : normalized;
}
String? pendingFoundationRecoveryReceipt(String sourcePath) =>
    _pendingFoundationReceipts[_foundationReceiptKey(sourcePath)];
void acknowledgeFoundationRecoveryReceipt(String sourcePath, String captureId) {
  final key = _foundationReceiptKey(sourcePath);
  if (_pendingFoundationReceipts[key] == captureId) {
    _pendingFoundationReceipts.remove(key);
  }
}
