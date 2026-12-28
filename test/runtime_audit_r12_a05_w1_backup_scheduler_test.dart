import 'package:flutter_test/flutter_test.dart';

import 'helpers/dart_library_source.dart';

String _library() => readDartLibrarySource('lib/app_split_01.dart');

String _method(String source, String declarationPrefix) =>
    extractDartMethodSource(source, declarationPrefix);

void main() {
  test('backup scheduling coalesces repeats within one login generation', () {
    final source = _library();
    final queue = _method(source, 'void _queueBackupsAfterLogin(int generation)');
    final drain = _method(source, 'Future<void> _drainBackupSequences()');

    expect(queue, contains('_backupGenerationCompleted == generation'));
    expect(queue, contains('_backupGenerationInProgress == generation'));
    expect(queue, contains('_pendingBackupGeneration == generation'));
    expect(queue, contains('_pendingBackupGeneration = generation'));
    expect(drain, contains('if (_backupSequenceRunning) return'));
    expect(drain, contains('while (_pendingBackupGeneration != null)'));
    expect(drain, contains('_backupGenerationCompleted = generation'));
  });

  test('a new login supersedes a delayed backup from the previous session', () {
    final source = _library();
    final startSync = _method(source, 'Future<void> _startSyncAfterLogin()');
    final logout = _method(source, 'Future<void> _stopSyncForLogout()');
    final backups = _method(source, 'Future<void> _runBackupsAfterLogin(int generation)');

    expect(startSync, contains('final loginGeneration = ++_loginGeneration'));
    expect(logout, contains('_loginGeneration++'));
    expect(logout, contains('_pendingBackupGeneration = null'));
    expect(backups, contains('Duration(seconds: 15)'));
    expect(backups, contains('if (!_isLoginGenerationActive(generation)) return'));
    expect(
      backups.indexOf('LocalAutoBackupService.runDueBackup'),
      lessThan(backups.lastIndexOf('if (!_isLoginGenerationActive(generation)) return')),
    );
    expect(
      backups.lastIndexOf('if (!_isLoginGenerationActive(generation)) return'),
      lessThan(backups.indexOf('GoogleDriveBackupService.runDueBackup')),
    );
  });

  test('local backup failure does not suppress Drive backup for active login',
      () {
    final backups = _method(
      _library(),
      'Future<void> _runBackupsAfterLogin(int generation)',
    );
    final localIndex = backups.indexOf('LocalAutoBackupService.runDueBackup');
    final driveIndex = backups.indexOf('GoogleDriveBackupService.runDueBackup');

    expect(localIndex, greaterThanOrEqualTo(0));
    expect(driveIndex, greaterThan(localIndex));
    expect(backups.substring(localIndex, driveIndex), contains('catch (_)'));
    expect(backups.substring(localIndex, driveIndex), contains('Keep Google Drive'));
    expect(backups.substring(driveIndex), contains('catch (_)'));
  });
}
