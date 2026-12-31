import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';

/// Local, physical SQLite recovery points. No app-level import, schema opening,
/// live-file replacement, or installer launch occurs in this class.
class PhysicalRecoveryArchive {
  static const receiptName = 'receipt.json';
  static const databaseName = 'preimage.sqlite';
  static const format = 'ventio-physical-recovery-v1';

  static Future<String> _hash(File file) async =>
      (await sha256.bind(file.openRead()).first).toString();

  static int _verifyDatabase(File file) {
    // An archive must be independently usable as a single hashed file, not
    // dependent on unverified sidecars in its directory.
    for (final suffix in ['-wal','-journal']) {
      final sidecar = File(file.path + suffix);
      if (sidecar.existsSync() && sidecar.lengthSync() > 0) {
        throw StateError('SQLite recovery image has an unverified sidecar.');
      }
    }
    final db = sqlite3.open(file.path, mode: OpenMode.readOnly);
    try {
      final rows = db.select('PRAGMA integrity_check');
      if (rows.length != 1 || rows.single.values.single != 'ok') {
        throw StateError('SQLite recovery image failed integrity check.');
      }
      return db.userVersion;
    } finally {
      db.dispose();
    }
  }

  /// SQLite online backup includes committed WAL pages and preserves rowids.
  /// The caller must invoke it before allowing the scoped mutation to start.
  /// A receipt is published only after closing and independently verifying
  /// the copy. Failed/incomplete folders cannot be used for recovery.
  static Future<Directory> capture({
    required File source,
    required Directory vault,
    required String operation,
    required String appVersion,
    Map<String, Object?> context = const {},
  }) async {
    if (!await source.exists() || await source.length() == 0) {
      throw StateError('There is no existing SQLite database to archive.');
    }
    if (operation.trim().isEmpty || appVersion.trim().isEmpty) {
      throw ArgumentError('An operation and app version are required.');
    }
    await vault.create(recursive: true);
    final folder = await vault.createTemp('checkpoint-');
    try {
    final image = File(p.join(folder.path, databaseName));
    final src = sqlite3.open(source.path, mode: OpenMode.readOnly);
    int version;
    try {
      src.execute('PRAGMA busy_timeout = 5000');
      // Pin a consistent read transaction before page backup. This includes
      // committed WAL data and does not alter the running store.
      src.execute('BEGIN');
      src.select('SELECT count(*) FROM sqlite_master');
      version = src.userVersion;
      final dst = sqlite3.open(image.path);
      try {
        dst.execute('PRAGMA synchronous = FULL');
        await src.backup(dst, nPage: 256).drain<void>();
        dst.execute('PRAGMA journal_mode = DELETE');
      } finally {
        dst.dispose();
      }
    } finally {
      src.dispose();
    }
    if (_verifyDatabase(image) != version) {
      throw StateError('SQLite recovery image schema version changed.');
    }
    final receipt = <String, Object?>{
      'format': format,
      'captureId': p.basename(folder.path),
      'operation': operation,
      'appVersion': appVersion,
      'capturedAt': DateTime.now().toUtc().toIso8601String(),
      'sqliteUserVersion': version,
      'bytes': await image.length(),
      'sha256': await _hash(image),
      'context': context,
    };
    final staged = File(p.join(folder.path, 'receipt.pending'));
    await staged.writeAsString(jsonEncode(receipt), flush: true);
    await staged.rename(p.join(folder.path, receiptName));
    await verify(folder);
    return folder;
    } catch (_) {
      // This directory was allocated for this attempt only. Do not leave a
      // partial copy of sensitive business data behind if capture fails.
      try { await folder.delete(recursive: true); } catch (_) {}
      rethrow;
    }
  }

  static Future<Map<String, dynamic>> verify(Directory folder) async {
    final receiptFile = File(p.join(folder.path, receiptName));
    final receipt = Map<String, dynamic>.from(
        jsonDecode(await receiptFile.readAsString()) as Map);
    final image = File(p.join(folder.path, databaseName));
    if (receipt['format'] != format ||
        receipt['captureId'] != p.basename(folder.path) ||
        receipt['operation'] is! String ||
        receipt['appVersion'] is! String ||
        receipt['capturedAt'] is! String ||
        receipt['bytes'] != await image.length() ||
        receipt['sha256'] != await _hash(image) ||
        receipt['sqliteUserVersion'] != _verifyDatabase(image)) {
      throw StateError('Invalid or damaged SQLite recovery checkpoint.');
    }
    return receipt;
  }

  /// Recover to an entirely new folder, never to the active database. The
  /// copied database must be inspected via raw read-only SQLite, because the
  /// current app's startup would repeat the original migrations.
  static Future<File> restoreForInspection({
    required Directory checkpoint,
    required Directory outputRoot,
  }) async {
    final receipt = await verify(checkpoint);
    await outputRoot.create(recursive: true);
    final output = await outputRoot.createTemp('isolated-recovery-');
    try {
    final copy = await File(p.join(checkpoint.path, databaseName))
        .copy(p.join(output.path, 'ventio-recovered.sqlite'));
    if (await copy.length() != receipt['bytes'] ||
        await _hash(copy) != receipt['sha256'] ||
        _verifyDatabase(copy) != receipt['sqliteUserVersion']) {
      throw StateError('Recovered SQLite copy did not match its checkpoint.');
    }
    await File(p.join(output.path, receiptName))
        .writeAsString(jsonEncode(receipt), flush: true);
    return copy;
    } catch (_) {
      try { await output.delete(recursive: true); } catch (_) {}
      rethrow;
    }
  }
}
