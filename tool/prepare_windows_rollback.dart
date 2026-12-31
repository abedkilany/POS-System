import 'dart:io';
import 'package:ventio/core/storage/sqlite/windows_rollback_preparation.dart';

Future<void> main(List<String> args) async {
  if (args.length != 4) {
    stderr.writeln('Usage: dart run tool/prepare_windows_rollback.dart <checkpoint-directory> <previous-installer> <independently-trusted-previous-manifest> <output-parent>');
    exitCode = 64;
    return;
  }
  try {
    final kit = await WindowsRollbackPreparation.prepare(
        checkpoint: Directory(args[0]), previousInstaller: File(args[1]),
        trustedPreviousManifest: File(args[2]), outputRoot: Directory(args[3]));
    stdout.writeln(kit.path);
    stdout.writeln('Prepared only. Publisher provenance and compatibility must be reviewed. Do not replace live data or execute the installer automatically.');
  } catch (error) {
    stderr.writeln('Rollback kit rejected: $error');
    exitCode = 1;
  }
}
