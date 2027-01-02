import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'package:ventio/core/contracts/application_session.dart';
import 'local_database_service.dart';

class LocalAutoBackupSettings {
  const LocalAutoBackupSettings({
    required this.enabled,
    required this.locationPath,
    required this.dailyCount,
    required this.weeklyCount,
    required this.monthlyCount,
  });

  final bool enabled;
  final String locationPath;
  final int dailyCount;
  final int weeklyCount;
  final int monthlyCount;

  LocalAutoBackupSettings copyWith({
    bool? enabled,
    String? locationPath,
    int? dailyCount,
    int? weeklyCount,
    int? monthlyCount,
  }) {
    return LocalAutoBackupSettings(
      enabled: enabled ?? this.enabled,
      locationPath: locationPath ?? this.locationPath,
      dailyCount: dailyCount ?? this.dailyCount,
      weeklyCount: weeklyCount ?? this.weeklyCount,
      monthlyCount: monthlyCount ?? this.monthlyCount,
    );
  }
}

class LocalAutoBackupStatus {
  const LocalAutoBackupStatus({
    this.isRunning = false,
    this.lastSuccessAt,
    this.lastError = '',
    this.message = '',
  });

  final bool isRunning;
  final DateTime? lastSuccessAt;
  final String lastError;
  final String message;
}

class LocalAutoBackupService {
  LocalAutoBackupService._();

  static const String _enabledKey = 'local_auto_backup_enabled_v1';
  static const String _locationKey = 'local_auto_backup_location_v1';
  static const String _dailyCountKey = 'local_auto_backup_daily_count_v1';
  static const String _weeklyCountKey = 'local_auto_backup_weekly_count_v1';
  static const String _monthlyCountKey = 'local_auto_backup_monthly_count_v1';
  static const String _lastSuccessKey = 'local_auto_backup_last_success_v1';
  static const String _manualOperationKey =
      'local_auto_backup_manual_operation_v1';
  static const String _recoveryOperationKey =
      'local_auto_backup_recovery_operation_v1';
  static const int defaultDailyCount = 7;
  static const int defaultWeeklyCount = 4;
  static const int defaultMonthlyCount = 3;

  static final ValueNotifier<LocalAutoBackupStatus> status =
      ValueNotifier<LocalAutoBackupStatus>(const LocalAutoBackupStatus());

  static bool _isRunning = false;

  @visibleForTesting
  static Future<void> Function(File file, List<int> bytes)?
      automaticBackupWriterForTesting;

  static Future<LocalAutoBackupSettings> loadSettings() async {
    return LocalAutoBackupSettings(
      enabled: LocalDatabaseService.getString(_enabledKey) == 'true',
      locationPath: LocalDatabaseService.getString(_locationKey) ??
          await defaultLocationPath(),
      dailyCount: _readPositiveInt(_dailyCountKey, defaultDailyCount),
      weeklyCount: _readPositiveInt(_weeklyCountKey, defaultWeeklyCount),
      monthlyCount: _readPositiveInt(_monthlyCountKey, defaultMonthlyCount),
    );
  }

  static DateTime? lastSuccessAt() {
    return DateTime.tryParse(
        LocalDatabaseService.getString(_lastSuccessKey) ?? '');
  }

  static Future<String> prepareManualBackupOperationId() async {
    return _prepareOperationId(_manualOperationKey);
  }

  static Future<String> prepareRecoveryCheckpointOperationId() async {
    return _prepareOperationId(_recoveryOperationKey);
  }

  static Future<void> completeRecoveryCheckpointOperation({
    String? operationId,
  }) async {
    final pending = LocalDatabaseService.getString(_recoveryOperationKey);
    if (operationId == null || pending == operationId) {
      await LocalDatabaseService.setString(_recoveryOperationKey, '');
    }
  }

  static Future<String> _prepareOperationId(String key) async {
    final existing = LocalDatabaseService.getString(key)?.trim();
    if (existing != null && existing.isNotEmpty) return existing;
    final random = Random.secure();
    final bytes = List<int>.generate(24, (_) => random.nextInt(256));
    final operationId = base64UrlEncode(bytes).replaceAll('=', '');
    await LocalDatabaseService.setString(key, operationId);
    return operationId;
  }

  static Future<void> saveSettings(LocalAutoBackupSettings settings) async {
    await LocalDatabaseService.setScalarStringsAtomically({
      _enabledKey: settings.enabled ? 'true' : 'false',
      _locationKey: settings.locationPath.trim(),
      _dailyCountKey: settings.dailyCount.clamp(1, 365).toString(),
      _weeklyCountKey: settings.weeklyCount.clamp(1, 52).toString(),
      _monthlyCountKey: settings.monthlyCount.clamp(1, 24).toString(),
    });
  }

  static Future<String> defaultLocationPath() async {
    if (kIsWeb) return 'Ventio/Backup';
    if (Platform.isWindows) {
      final programData = Platform.environment['ProgramData'];
      if (programData != null && programData.trim().isNotEmpty) {
        return '${programData.trim()}\\Ventio\\Backup';
      }
      return r'C:\ProgramData\Ventio\Backup';
    }
    final support = await getApplicationSupportDirectory();
    return '${support.path}${Platform.pathSeparator}Backup';
  }

  static Future<void> runDueBackup(BackupSession store, {DateTime? now}) async {
    if (_isRunning || kIsWeb) {
      return;
    }
    if (store.runtime.identity.isClient) {
      return;
    }
    final settings = await loadSettings();
    if (!settings.enabled) {
      return;
    }
    final dueAt = now ?? DateTime.now();
    final scheduled = DateTime(dueAt.year, dueAt.month, dueAt.day, 2);
    if (dueAt.isBefore(scheduled)) {
      return;
    }
    final existingDaily = File(
      '${settings.locationPath}${Platform.pathSeparator}Daily'
      '${Platform.pathSeparator}ventio_daily_${_dateStamp(dueAt)}.vtb',
    );
    final lastSuccess = lastSuccessAt();
    if (lastSuccess != null &&
        lastSuccess.year == dueAt.year &&
        lastSuccess.month == dueAt.month &&
        lastSuccess.day == dueAt.day &&
        await existingDaily.exists() &&
        await _isVerifiedAutomaticBackup(existingDaily, store, dueAt)) {
      return;
    }
    // The preceding filesystem/settings checks await; exclude overlap before starting.
    if (_isRunning) return;
    await createBackupNow(store, settings: settings, reason: 'auto', now: dueAt);
  }

  static Future<File> createBackupNow(
    BackupSession store, {
    LocalAutoBackupSettings? settings,
    String reason = 'manual',
    String? operationId,
    DateTime? now,
  }) async {
    if (_isRunning) {
      throw StateError('Backup is already running.');
    }
    if (kIsWeb) {
      throw UnsupportedError('Local automatic backup is not supported on Web.');
    }
    if (store.runtime.identity.isClient) {
      throw StateError('Local backup is only available on the Host device.');
    }

    _isRunning = true;
    status.value = const LocalAutoBackupStatus(
        isRunning: true, message: 'Creating local backup...');
    try {
      final resolved = settings ?? await loadSettings();
      final root = Directory(resolved.locationPath.trim().isEmpty
          ? await defaultLocationPath()
          : resolved.locationPath.trim());
      final dailyDir = Directory('${root.path}${Platform.pathSeparator}Daily');
      final weeklyDir =
          Directory('${root.path}${Platform.pathSeparator}Weekly');
      final monthlyDir =
          Directory('${root.path}${Platform.pathSeparator}Monthly');
      final manualDir =
          Directory('${root.path}${Platform.pathSeparator}Backup now');
      final recoveryDir = Directory(
          '${root.path}${Platform.pathSeparator}Recovery checkpoints');
      await dailyDir.create(recursive: true);
      await weeklyDir.create(recursive: true);
      await monthlyDir.create(recursive: true);
      await manualDir.create(recursive: true);
      await recoveryDir.create(recursive: true);

      final timestamp = now ?? DateTime.now();
      final recoverySecret = store.runtime.identity.recoveryKey.trim();
      if (recoverySecret.length < 8) {
        throw StateError(
          'A valid Store Recovery Key is required before encrypted automatic backups can run.',
        );
      }
      final stableOperationId = switch (reason) {
        'manual' => operationId ?? await prepareManualBackupOperationId(),
        'disaster_recovery_checkpoint' =>
          operationId ?? await prepareRecoveryCheckpointOperationId(),
        _ => null,
      };
      if (stableOperationId != null) {
        final destination = reason == 'manual' ? manualDir : recoveryDir;
        final existing = await _findVerifiedOperation(
          destination,
          stableOperationId,
          reason,
          store,
          recoverySecret,
        );
        if (existing != null) {
          await LocalDatabaseService.setString(_lastSuccessKey,
              timestamp.toIso8601String());
          if (reason == 'manual') {
            await LocalDatabaseService.setString(_manualOperationKey, '');
          }
          status.value = LocalAutoBackupStatus(
              lastSuccessAt: timestamp,
              message: reason == 'manual'
                  ? 'Manual local backup completed.'
                  : 'Disaster-recovery checkpoint completed.');
          return existing;
        }
      }
      status.value = const LocalAutoBackupStatus(
          isRunning: true, message: 'Compressing backup...');
      final encryptedBackup =
          await store.recovery.exportEncryptedBackupJson(recoverySecret);
      final bytes = await compute(
        _buildZipBytesInIsolate,
        <String, String>{
          'backupJson': encryptedBackup,
          'generatedAt': timestamp.toIso8601String(),
          'reason': reason,
          if (stableOperationId != null) 'operationId': stableOperationId,
        },
      );

      if (reason == 'manual' || reason == 'disaster_recovery_checkpoint') {
        final isRecovery = reason == 'disaster_recovery_checkpoint';
        final destination = isRecovery ? recoveryDir : manualDir;
        final prefix =
            isRecovery ? 'ventio_recovery_checkpoint' : 'ventio_manual';
        final safeOperationId = stableOperationId == null
            ? null
            : base64UrlEncode(utf8.encode(stableOperationId))
                .replaceAll('=', '');
        final baseName = stableOperationId == null
            ? '${prefix}_${_dateTimeStamp(timestamp)}'
            : '${prefix}_$safeOperationId';
        var file = File(
            '${destination.path}${Platform.pathSeparator}$baseName.vtb');
        var collision = 1;
        while (await file.exists()) {
          file = File(
              '${destination.path}${Platform.pathSeparator}${baseName}_$collision.vtb');
          collision += 1;
        }
        // Never expose a partial backup under a final .vtb filename.
        final staging = await destination.createTemp('.ventio-staging-');
        try {
          final partial = File(
              '${staging.path}${Platform.pathSeparator}backup.part');
          await partial.writeAsBytes(bytes, flush: true);
          if (await partial.length() != bytes.length ||
              (await sha256.bind(partial.openRead()).first).toString() !=
                  sha256.convert(bytes).toString()) {
            throw StateError('Local backup artifact failed write verification.');
          }
          await partial.rename(file.path);
        } finally {
          await staging.delete(recursive: true);
        }
        // A complete verified encrypted archive is a recovery asset even if
        // success metadata fails. Preserve it, report failure, and do not trim.
        await LocalDatabaseService.setString(
            _lastSuccessKey, timestamp.toIso8601String());
        if (stableOperationId != null && !isRecovery) {
          await LocalDatabaseService.setString(_manualOperationKey, '');
        }
        if (isRecovery) {
          await _trimBackups(recoveryDir, 5);
        }
        status.value = LocalAutoBackupStatus(
            lastSuccessAt: timestamp,
            message: isRecovery
                ? 'Disaster-recovery checkpoint completed.'
                : 'Manual local backup completed.');
        return file;
      }

      final dailyFile = File(
          '${dailyDir.path}${Platform.pathSeparator}ventio_daily_${_dateStamp(timestamp)}.vtb');
      if (await dailyFile.exists()) {
        if (!await _isVerifiedAutomaticBackup(dailyFile, store, timestamp)) {
          await _preserveInvalidDailyBackup(dailyFile, recoveryDir);
        }
      }
      if (!await dailyFile.exists()) {
        final staging = await dailyDir.createTemp('.ventio-staging-');
        try {
          final partial = File(
              '${staging.path}${Platform.pathSeparator}backup.part');
          await _writeAutomaticBackupBytes(partial, bytes);
          if (await partial.length() != bytes.length ||
              (await sha256.bind(partial.openRead()).first).toString() !=
                  sha256.convert(bytes).toString() ||
              !await _isVerifiedAutomaticBackup(partial, store, timestamp)) {
            throw StateError('Local backup artifact failed write verification.');
          }
          await partial.rename(dailyFile.path);
        } finally {
          if (await staging.exists()) await staging.delete(recursive: true);
        }
      }
      if (!await _isVerifiedAutomaticBackup(dailyFile, store, timestamp)) {
        throw StateError('Published daily backup artifact failed verification.');
      }

      final weekStamp = _weekStamp(timestamp);
      final weeklyFile = File(
          '${weeklyDir.path}${Platform.pathSeparator}ventio_weekly_$weekStamp.vtb');
      if (!await weeklyFile.exists()) {
        await dailyFile.copy(weeklyFile.path);
      }

      final monthStamp =
          '${timestamp.year.toString().padLeft(4, '0')}_${timestamp.month.toString().padLeft(2, '0')}';
      final monthlyFile = File(
          '${monthlyDir.path}${Platform.pathSeparator}ventio_monthly_$monthStamp.vtb');
      if (!await monthlyFile.exists()) {
        await dailyFile.copy(monthlyFile.path);
      }

      await _trimBackups(dailyDir, resolved.dailyCount);
      await _trimBackups(weeklyDir, resolved.weeklyCount);
      await _trimBackups(monthlyDir, resolved.monthlyCount);

      await LocalDatabaseService.setString(
          _lastSuccessKey, timestamp.toIso8601String());
      status.value = LocalAutoBackupStatus(
          lastSuccessAt: timestamp, message: 'Local backup completed.');
      return dailyFile;
    } catch (error) {
      status.value = LocalAutoBackupStatus(
          lastError: error.toString(), message: 'Local backup failed.');
      rethrow;
    } finally {
      _isRunning = false;
      Timer(const Duration(seconds: 5), () {
        if (!status.value.isRunning) {
          status.value =
              LocalAutoBackupStatus(lastSuccessAt: status.value.lastSuccessAt);
        }
      });
    }
  }

  static int _readPositiveInt(String key, int fallback) {
    final value = int.tryParse(LocalDatabaseService.getString(key) ?? '');
    if (value == null || value <= 0) return fallback;
    return value;
  }

  static Future<void> _writeAutomaticBackupBytes(File file, List<int> bytes) {
    final writer = automaticBackupWriterForTesting;
    if (writer != null) return writer(file, bytes);
    return file.writeAsBytes(bytes, flush: true);
  }

  static Future<void> _preserveInvalidDailyBackup(
    File dailyFile,
    Directory recoveryDir,
  ) async {
    final originalName = dailyFile.uri.pathSegments.last;
    var preserved = File(
        '${recoveryDir.path}${Platform.pathSeparator}$originalName.preserved');
    var suffix = 1;
    while (await preserved.exists()) {
      preserved = File(
          '${recoveryDir.path}${Platform.pathSeparator}$originalName.$suffix.preserved');
      suffix += 1;
    }
    await dailyFile.rename(preserved.path);
  }

  static String _dateStamp(DateTime value) =>
      '${value.year.toString().padLeft(4, '0')}_${value.month.toString().padLeft(2, '0')}_${value.day.toString().padLeft(2, '0')}';

  static String _dateTimeStamp(DateTime value) =>
      '${_dateStamp(value)}_${value.hour.toString().padLeft(2, '0')}_${value.minute.toString().padLeft(2, '0')}_${value.second.toString().padLeft(2, '0')}';

  static String _weekStamp(DateTime value) {
    final week = _isoWeekNumber(value).toString().padLeft(2, '0');
    return '${value.year.toString().padLeft(4, '0')}_W$week';
  }

  static int _isoWeekNumber(DateTime date) {
    final dayOfYear = date.difference(DateTime(date.year)).inDays + 1;
    final woy = ((dayOfYear - date.weekday + 10) / 7).floor();
    if (woy < 1) {
      return _isoWeekNumber(DateTime(date.year - 1, 12, 31));
    }
    if (woy == 53 && DateTime(date.year, 12, 31).weekday < DateTime.thursday) {
      return 1;
    }
    return woy;
  }

  static Future<bool> _isVerifiedAutomaticBackup(
    File file,
    BackupSession store,
    DateTime date,
  ) async {
    try {
      final bytes = await file.readAsBytes();
      if (bytes.isEmpty) return false;
      final archive = ZipDecoder().decodeBytes(bytes, verify: true);
      final manifestFile = archive.findFile('manifest.json');
      final backupFile = archive.findFile('backup.json');
      if (manifestFile == null || backupFile == null) return false;
      final manifest = jsonDecode(
        utf8.decode(manifestFile.content as List<int>),
      );
      if (manifest is! Map ||
          manifest['type'] != 'local-auto-backup' ||
          manifest['reason'] != 'auto' ||
          manifest['encrypted'] != true ||
          manifest['generatedAt'] is! String ||
          DateTime.tryParse(manifest['generatedAt'] as String)?.year !=
              date.year ||
          DateTime.tryParse(manifest['generatedAt'] as String)?.month !=
              date.month ||
          DateTime.tryParse(manifest['generatedAt'] as String)?.day !=
              date.day) {
        return false;
      }
      final encrypted = utf8.decode(backupFile.content as List<int>);
      final recoverySecret = store.runtime.identity.recoveryKey.trim();
      if (recoverySecret.length < 8 ||
          !store.recovery.isEncryptedBackupJson(encrypted)) {
        return false;
      }
      final cleartext =
          store.recovery.decryptBackupJson(encrypted, recoverySecret);
      return store.recovery.validateBackupJson(cleartext).isValid;
    } on Object {
      return false;
    }
  }

  static Future<void> _trimBackups(Directory dir, int keep) async {
    if (!await dir.exists()) {
      return;
    }
    final files = <File>[];
    await for (final entity in dir.list(followLinks: false)) {
      if (entity is File && entity.path.toLowerCase().endsWith('.vtb')) {
        files.add(entity);
      }
    }
    files
        .sort((a, b) => b.statSync().modified.compareTo(a.statSync().modified));
    final limit = keep.clamp(1, 1000).toInt();
    for (final file in files.skip(limit)) {
      try {
        await file.delete();
      } catch (_) {}
    }
  }

  static Future<File?> _findVerifiedOperation(
    Directory directory,
    String operationId,
    String reason,
    BackupSession store,
    String recoverySecret,
  ) async {
    await for (final entity in directory.list(followLinks: false)) {
      if (entity is! File || !entity.path.toLowerCase().endsWith('.vtb')) {
        continue;
      }
      try {
        final bytes = await entity.readAsBytes();
        if (bytes.isEmpty) continue;
        final archive = ZipDecoder().decodeBytes(bytes);
        final manifestFile = archive.findFile('manifest.json');
        if (manifestFile == null) continue;
        final manifest = jsonDecode(utf8.decode(
            manifestFile.content as List<int>)) as Map<String, dynamic>;
        if (manifest['reason'] == reason &&
            manifest['operationId'] == operationId &&
            manifest['encrypted'] == true &&
            archive.findFile('backup.json') != null) {
          final encrypted = store.recovery
              .extractBackupJsonFromLocalBackupArchiveBytes(bytes);
          if (!store.recovery.isEncryptedBackupJson(encrypted)) continue;
          final decrypted =
              store.recovery.decryptBackupJson(encrypted, recoverySecret);
          if (!store.recovery.validateBackupJson(decrypted).isValid) continue;
          return entity;
        }
      } catch (_) {
        // A corrupt or unreadable archive is not evidence of a completed intent.
      }
    }
    return null;
  }
}

List<int> _buildZipBytesInIsolate(Map<String, String> input) {
  final backupBytes = utf8.encode(input['backupJson']!);
  final generatedAt = DateTime.parse(input['generatedAt']!);
  final manifest = jsonEncode(<String, Object?>{
    'app': 'Ventio',
    'type': 'local-auto-backup',
    'reason': input['reason']!,
    'generatedAt': generatedAt.toIso8601String(),
    'content': 'backup.json',
    'encrypted': true,
    'cipher': 'aes-256-gcm',
    'keySource': 'store-recovery-key',
    if (input['operationId'] != null) 'operationId': input['operationId'],
  });
  final manifestBytes = utf8.encode(manifest);
  final archive = Archive()
    ..addFile(ArchiveFile('backup.json', backupBytes.length, backupBytes))
    ..addFile(
        ArchiveFile('manifest.json', manifestBytes.length, manifestBytes));
  return ZipEncoder().encode(archive);
}
