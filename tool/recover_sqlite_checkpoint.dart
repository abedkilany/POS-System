import 'dart:io';
import 'package:ventio/core/storage/sqlite/physical_recovery_archive.dart';

/// Prepare a verified isolated copy. This never overwrites active Ventio data.
Future<void> main(List<String> args) async {
  if (args.length != 2) {
    stderr.writeln('Usage: dart run tool/recover_sqlite_checkpoint.dart <checkpoint-directory> <output-parent>');
    exitCode = 64;
    return;
  }
  try {
    final result = await PhysicalRecoveryArchive.restoreForInspection(
      checkpoint: Directory(args[0]), outputRoot: Directory(args[1]));
    stdout.writeln(result.path);
    stdout.writeln('Inspect with read-only SQLite. Do not start Ventio on this copy.');
  } catch (error) {
    stderr.writeln('Recovery rejected: $error');
    exitCode = 1;
  }
}
