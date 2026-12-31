import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'physical_recovery_archive.dart';

/// Prepares an independent rollback kit. It never launches an installer or
/// replaces active data. The operator must supply a separately trusted stable
/// manifest for the old release; matching hashes are not publisher signatures.
class WindowsRollbackPreparation {
  static Future<Directory> prepare({
    required Directory checkpoint,
    required File previousInstaller,
    required File trustedPreviousManifest,
    required Directory outputRoot,
  }) async {
    final receipt = await PhysicalRecoveryArchive.verify(checkpoint);
    if (receipt['operation'] != 'windows-before-installer') {
      throw StateError('Checkpoint is not associated with a Windows update.');
    }
    final metadata = Map<String,dynamic>.from(receipt['context'] as Map);
    final manifest = Map<String,dynamic>.from(
        jsonDecode(await trustedPreviousManifest.readAsString()) as Map);
    final windows = Map<String,dynamic>.from(manifest['windows'] as Map);
    final version = manifest['version'];
    final build = int.tryParse(manifest['build'].toString());
    final oldHash = windows['sha256']?.toString().toLowerCase() ?? '';
    final oldSize = int.tryParse(windows['size'].toString());
    final targetHash = metadata['targetSha256']?.toString().toLowerCase() ?? '';
    final targetBuild = int.tryParse(metadata['targetBuild'].toString());
    final targetVersion = metadata['targetVersion']?.toString() ?? '';
    final validHash = RegExp(r'^[0-9a-f]{64}$');
    if (manifest['channel'] != 'stable' || build == null || build <= 0 ||
        version is! String || receipt['appVersion'] != '$version+$build' ||
        !validHash.hasMatch(oldHash) || !validHash.hasMatch(targetHash) ||
        targetBuild == null || targetVersion.isEmpty ||
        (targetVersion == version && targetBuild <= build) ||
        targetHash == oldHash || oldSize == null || oldSize <= 0 ||
        await previousInstaller.length() != oldSize ||
        (await sha256.bind(previousInstaller.openRead()).first).toString() != oldHash) {
      throw StateError('Previous release does not match the verified update checkpoint.');
    }

    // Copy only into a newly allocated directory. Keep pre-update and current
    // installation data untouched. A kit is ready only after re-verification.
    final copy = await PhysicalRecoveryArchive.restoreForInspection(
        checkpoint: checkpoint, outputRoot: outputRoot);
    final output = copy.parent;
    final installer = await previousInstaller.copy(p.join(output.path, 'previous-installer.exe'));
    if (await installer.length() != oldSize ||
        (await sha256.bind(installer.openRead()).first).toString() != oldHash) {
      throw StateError('Staged previous installer failed verification.');
    }
    await File(p.join(output.path, 'rollback-kit.json')).writeAsString(
        jsonEncode({
          'checkpoint': receipt,
          'previousVersion': version,
          'previousBuild': build,
          'previousInstallerSha256': oldHash,
          'previousInstallerBytes': oldSize,
          'trustedPreviousManifest': manifest,
          'disposition': 'PREPARED_ONLY_REQUIRES_OFFLINE_COMPATIBILITY_AND_PUBLISHER_REVIEW',
        }), flush: true);
    return output;
  }
}
