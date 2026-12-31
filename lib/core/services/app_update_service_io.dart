import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../app_brand.dart';
import 'local_database_service.dart';
import '../storage/sqlite/sqlite_database_connection.dart';
import '../storage/sqlite/sqlite_migration_manager.dart';

class AppUpdateInfo {
  const AppUpdateInfo({
    required this.version,
    required this.build,
    this.channel = 'stable',
    this.notes = const <String>[],
    this.windowsUrl = '',
    this.sha256 = '',
    this.sizeBytes = 0,
    this.required = false,
  });

  final String version;
  final int build;
  final String channel;
  final List<String> notes;
  final String windowsUrl;
  final String sha256;
  final int sizeBytes;
  final bool required;

  String get displayVersion => '$version+$build';

  bool get hasWindowsInstaller => windowsUrl.trim().isNotEmpty;

  bool isNewerThan(String currentVersion, int currentBuild) {
    final versionCompare =
        _compareSemanticVersion(version, currentVersion.trim());
    if (versionCompare != 0) return versionCompare > 0;
    return build > currentBuild;
  }

  static AppUpdateInfo fromJson(Map<String, dynamic> json) {
    final windows = json['windows'] is Map
        ? Map<String, dynamic>.from(json['windows'] as Map)
        : const <String, dynamic>{};
    final rawNotes = json['notes'];
    final notes = rawNotes is List
        ? rawNotes.map((item) => item.toString()).toList()
        : rawNotes == null || rawNotes.toString().trim().isEmpty
            ? const <String>[]
            : <String>[rawNotes.toString()];
    return AppUpdateInfo(
      version: (json['version'] ?? '').toString().trim(),
      build: int.tryParse((json['build'] ?? '').toString()) ?? 0,
      channel: (json['channel'] ?? 'stable').toString().trim(),
      notes: notes,
      windowsUrl: (windows['url'] ?? json['windowsUrl'] ?? '').toString(),
      sha256: (windows['sha256'] ?? json['sha256'] ?? '').toString().trim(),
      sizeBytes: int.tryParse(
              (windows['size'] ?? json['size'] ?? '').toString().trim()) ??
          0,
      required: json['required'] == true,
    );
  }
}

class AppUpdateDownloadRecord {
  const AppUpdateDownloadRecord({
    required this.version,
    required this.build,
    required this.installerPath,
    required this.sha256,
    required this.downloadedAt,
  });

  final String version;
  final int build;
  final String installerPath;
  final String sha256;
  final DateTime downloadedAt;

  bool matches(AppUpdateInfo update) =>
      version == update.version &&
      build == update.build &&
      sha256 == update.sha256.trim().toLowerCase();

  Map<String, dynamic> toJson() => <String, dynamic>{
        'version': version,
        'build': build,
        'installerPath': installerPath,
        'sha256': sha256,
        'downloadedAt': downloadedAt.toIso8601String(),
      };

  static AppUpdateDownloadRecord? fromJson(Map<String, dynamic> json) {
    final version = (json['version'] ?? '').toString().trim();
    final build = int.tryParse((json['build'] ?? '').toString()) ?? 0;
    final path = (json['installerPath'] ?? '').toString().trim();
    final sha256 = (json['sha256'] ?? '').toString().trim().toLowerCase();
    final downloadedAt =
        DateTime.tryParse((json['downloadedAt'] ?? '').toString()) ??
            DateTime.fromMillisecondsSinceEpoch(0);
    if (version.isEmpty || build <= 0 || path.isEmpty) return null;
    return AppUpdateDownloadRecord(
      version: version,
      build: build,
      installerPath: path,
      sha256: sha256,
      downloadedAt: downloadedAt,
    );
  }
}

class AppUpdateUiState {
  const AppUpdateUiState({
    this.latest,
    this.lastCheckedAt,
    this.checking = false,
    this.downloading = false,
    this.installing = false,
    this.downloadProgress,
    this.downloadedInstallerPath,
    this.lastError = '',
  });

  final AppUpdateInfo? latest;
  final DateTime? lastCheckedAt;
  final bool checking;
  final bool downloading;
  final bool installing;
  final double? downloadProgress;
  final String? downloadedInstallerPath;
  final String lastError;

  bool get hasUpdate =>
      latest?.isNewerThan(AppBrand.versionName, AppBrand.buildNumber) ?? false;

  bool get readyToInstall =>
      hasUpdate &&
      downloadedInstallerPath != null &&
      downloadedInstallerPath!.trim().isNotEmpty;

  AppUpdateUiState copyWith({
    AppUpdateInfo? latest,
    bool clearLatest = false,
    DateTime? lastCheckedAt,
    bool clearLastCheckedAt = false,
    bool? checking,
    bool? downloading,
    bool? installing,
    double? downloadProgress,
    bool clearDownloadProgress = false,
    String? downloadedInstallerPath,
    bool clearDownloadedInstallerPath = false,
    String? lastError,
    bool clearLastError = false,
  }) {
    return AppUpdateUiState(
      latest: clearLatest ? null : latest ?? this.latest,
      lastCheckedAt:
          clearLastCheckedAt ? null : lastCheckedAt ?? this.lastCheckedAt,
      checking: checking ?? this.checking,
      downloading: downloading ?? this.downloading,
      installing: installing ?? this.installing,
      downloadProgress: clearDownloadProgress
          ? null
          : downloadProgress ?? this.downloadProgress,
      downloadedInstallerPath: clearDownloadedInstallerPath
          ? null
          : downloadedInstallerPath ?? this.downloadedInstallerPath,
      lastError: clearLastError ? '' : lastError ?? this.lastError,
    );
  }
}

class AppUpdateService {
  AppUpdateService({
    http.Client? client,
    HttpClient Function()? downloadClientFactory,
  })  : _client = client ?? http.Client(),
        _downloadClientFactory = downloadClientFactory ?? HttpClient.new;

  static final ValueNotifier<AppUpdateUiState> status =
      ValueNotifier<AppUpdateUiState>(const AppUpdateUiState());
  static const _downloadRecordKey = 'ventio_update_download_record_v1';

  static const _manifestUrl = String.fromEnvironment(
    'VENTIO_UPDATE_URL',
    defaultValue: 'https://ventioapp.com/releases/latest.json',
  );

  final http.Client _client;
  final HttpClient Function() _downloadClientFactory;
  Future<AppUpdateInfo?>? _checkInFlight;

  bool get isSupported => !kIsWeb && Platform.isWindows;

  Future<AppUpdateInfo?> fetchLatest() async {
    if (!isSupported || _manifestUrl.trim().isEmpty) return null;
    final response = await _client
        .get(Uri.parse(_manifestUrl.trim()))
        .timeout(const Duration(seconds: 8));
    if (response.statusCode == 404) return null;
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw StateError('Update manifest returned HTTP ${response.statusCode}.');
    }
    final decoded = jsonDecode(response.body);
    if (decoded is! Map) throw StateError('Update manifest is invalid.');
    final update = AppUpdateInfo.fromJson(Map<String, dynamic>.from(decoded));
    final installer = Uri.tryParse(update.windowsUrl.trim());
    if (!RegExp(r'^\d+\.\d+\.\d+(?:[-+][0-9A-Za-z.-]+)?$').hasMatch(update.version) ||
        update.build <= 0 ||
        installer == null ||
        !const {'http', 'https'}.contains(installer.scheme) ||
        installer.host.isEmpty ||
        update.sizeBytes < 0 ||
        (update.sha256.isNotEmpty &&
            !RegExp(r'^[0-9a-fA-F]{64}$').hasMatch(update.sha256))) {
      throw StateError('Update manifest is invalid.');
    }
    return update;
  }

  Future<AppUpdateInfo?> checkForUpdate() {
    final pending = _checkInFlight;
    if (pending != null) return pending;
    late final Future<AppUpdateInfo?> tracked;
    tracked = _performUpdateCheck().whenComplete(() {
      if (identical(_checkInFlight, tracked)) _checkInFlight = null;
    });
    _checkInFlight = tracked;
    return tracked;
  }

  Future<AppUpdateInfo?> _performUpdateCheck() async {
    status.value = status.value.copyWith(
      checking: true,
      clearLastError: true,
    );
    try {
      final update = await fetchLatest();
      if (update == null) {
        await clearDownloadedUpdate();
        status.value = status.value.copyWith(
          clearLatest: true,
          clearLastCheckedAt: true,
          checking: false,
          downloading: false,
          installing: false,
          clearDownloadProgress: true,
          clearDownloadedInstallerPath: true,
        );
        return null;
      }

      final latest =
          update.isNewerThan(AppBrand.versionName, AppBrand.buildNumber)
              ? update
              : null;
      if (latest == null) await clearDownloadedUpdate();
      final restoredPath =
          latest == null ? null : await getDownloadedInstallerPath(update);
      status.value = status.value.copyWith(
        latest: latest,
        clearLatest: latest == null,
        lastCheckedAt: DateTime.now(),
        checking: false,
        downloading: false,
        installing: false,
        downloadProgress: latest == null || restoredPath == null
            ? null
            : status.value.downloadProgress,
        downloadedInstallerPath: restoredPath,
        clearDownloadedInstallerPath: restoredPath == null,
      );
      return latest;
    } catch (error) {
      status.value = status.value.copyWith(
        clearLatest: true,
        checking: false,
        downloading: false,
        installing: false,
        clearDownloadProgress: true,
        clearDownloadedInstallerPath: true,
        lastCheckedAt: DateTime.now(),
        lastError: error.toString(),
      );
      rethrow;
    }
  }

  Future<String> downloadUpdate(
    AppUpdateInfo update, {
    void Function(double progress)? onProgress,
    void Function(void Function())? registerCancel,
  }) async {
    if (!isSupported) {
      throw UnsupportedError('Ventio updates are only supported on Windows.');
    }
    // Reuse only a file independently checked against the supplied release
    // digest. A same-version record alone is not proof of intact bytes.
    if (update.sha256.trim().isNotEmpty) {
      final cached = await _readMatchingInstallerPath(update);
      if (cached != null) {
        status.value = status.value.copyWith(
          latest: update,
          downloading: false,
          installing: false,
          downloadProgress: 1,
          downloadedInstallerPath: cached,
          clearLastError: true,
        );
        onProgress?.call(1);
        return cached;
      }
    }
    final uri = Uri.parse(update.windowsUrl.trim());
    final client = _downloadClientFactory();
    var cancelled = false;
    registerCancel?.call(() {
      cancelled = true;
      client.close(force: true);
    });

    // Each attempt owns its own directory. Do not truncate a previously
    // downloaded installer or expose a partial path as ready to install.
    Directory? attemptDirectory;
    final bytes = <int>[];
    var received = 0;
    status.value = status.value.copyWith(
      latest: update,
      downloading: true,
      installing: false,
      downloadProgress: 0,
      clearLastError: true,
    );
    try {
      final request = await client.getUrl(uri);
      final response = await request.close();
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw StateError(
            'Update download failed: HTTP ${response.statusCode}.');
      }
      if (cancelled) throw StateError('Update download cancelled.');

      final temp = await Directory.systemTemp.createTemp('ventio-update-');
      attemptDirectory = temp;
      final partial = File('${temp.path}${Platform.pathSeparator}installer.part');
      final sink = partial.openWrite();
      final responseLength = response.contentLength;
      final total = responseLength > 0
          ? responseLength
          : update.sizeBytes > 0
              ? update.sizeBytes
              : 0;
      try {
        await for (final chunk in response) {
          if (cancelled) throw StateError('Update download cancelled.');
          bytes.addAll(chunk);
          sink.add(chunk);
          received += chunk.length;
          if (total > 0) {
            final progress = received / total;
            status.value = status.value.copyWith(downloadProgress: progress);
            onProgress?.call(progress);
          }
        }
      } finally {
        await sink.close();
      }
      if (cancelled) throw StateError('Update download cancelled.');
      if (received == 0 ||
          (responseLength > 0 && received != responseLength) ||
          (update.sizeBytes > 0 && received != update.sizeBytes)) {
        throw StateError('Downloaded update has an unexpected size.');
      }

      final expectedHash = update.sha256.trim().toLowerCase();
      if (expectedHash.isNotEmpty &&
          sha256.convert(bytes).toString().toLowerCase() != expectedHash) {
        throw StateError('Downloaded update failed integrity verification.');
      }

      final installer = await partial.rename(
        '${temp.path}${Platform.pathSeparator}VentioSetup.exe',
      );
      if (cancelled) throw StateError('Update download cancelled.');
      await _saveDownloadedUpdate(update, installer.path);
      status.value = status.value.copyWith(
        downloading: false,
        installing: false,
        downloadProgress: 1,
        downloadedInstallerPath: installer.path,
        clearLastError: true,
      );
      return installer.path;
    } catch (error) {
      // No rejected/cancelled attempt is registered. Delete both the staging
      // file and any renamed installer if validation or record persistence fails.
      Object? cleanupError;
      final temp = attemptDirectory;
      if (temp != null) {
        try {
          await temp.delete(recursive: true);
        } catch (failure) {
          cleanupError = failure;
        }
      }
      final failure = cancelled
          ? StateError('Update download cancelled.')
          : error;
      status.value = status.value.copyWith(
        downloading: false,
        installing: false,
        clearDownloadProgress: true,
        clearDownloadedInstallerPath: true,
        lastError: cleanupError == null
            ? (cancelled ? '' : failure.toString())
            : 'Update cleanup failed: $cleanupError',
      );
      if (cleanupError != null) {
        throw StateError('$failure; update cleanup failed: $cleanupError');
      }
      if (cancelled) throw failure;
      rethrow;
    } finally {
      client.close(force: true);
    }
  }

  Future<String?> _readMatchingInstallerPath(AppUpdateInfo update) async {
    final raw = LocalDatabaseService.getString(_downloadRecordKey);
    if (raw == null || raw.trim().isEmpty) return null;
    try {
      final parsed = jsonDecode(raw);
      if (parsed is! Map) return null;
      final record =
          AppUpdateDownloadRecord.fromJson(Map<String, dynamic>.from(parsed));
      if (record == null || !record.matches(update)) return null;
      final file = File(record.installerPath);
      if (!await file.exists()) return null;
      final length = await file.length();
      if (length == 0 || (update.sizeBytes > 0 && length != update.sizeBytes)) {
        return null;
      }
      final expectedHash = update.sha256.trim().toLowerCase();
      if (expectedHash.isNotEmpty &&
          (await sha256.bind(file.openRead()).first).toString() != expectedHash) {
        return null;
      }
      return file.path;
    } catch (_) {
      return null;
    }
  }

  Future<String?> getDownloadedInstallerPath(AppUpdateInfo update) async {
    final path = await _readMatchingInstallerPath(update);
    if (path == null &&
        LocalDatabaseService.getString(_downloadRecordKey) != null) {
      await clearDownloadedUpdate();
    }
    return path;
  }

  Future<void> clearDownloadedUpdate() async {
    await LocalDatabaseService.deleteString(_downloadRecordKey);
    status.value = status.value.copyWith(clearDownloadedInstallerPath: true);
  }

  Future<void> _saveDownloadedUpdate(
    AppUpdateInfo update,
    String installerPath,
  ) async {
    final record = AppUpdateDownloadRecord(
      version: update.version,
      build: update.build,
      installerPath: installerPath,
      sha256: update.sha256.trim().toLowerCase(),
      downloadedAt: DateTime.now(),
    );
    await LocalDatabaseService.setString(
        _downloadRecordKey, jsonEncode(record.toJson()));
  }

  Future<void> launchInstaller(String installerPath) async {
    if (!isSupported) {
      throw UnsupportedError('Ventio updates are only supported on Windows.');
    }
    final update = status.value.latest;
    final verifiedPath = update == null
        ? null
        : await getDownloadedInstallerPath(update);
    if (update == null || !update.isNewerThan(AppBrand.versionName, AppBrand.buildNumber) ||
        verifiedPath == null || verifiedPath != installerPath) {
      throw StateError('Downloaded update installer is missing or failed validation.');
    }
    // Keep the exact pre-dispatch business database and target release identity.
    // This is a local recovery point; it does not authorize a downgrade.
    await LocalDatabaseService.flushPendingWrites();
    final db = SqliteMigrationManager.database;
    if (db == null) throw StateError('No SQLite store to protect before update.');
    await db.transaction(() async {
      await db.customStatement('UPDATE migration_meta SET value=value WHERE key=?',
          ['sqlite_foundation_version']);
      final mainFile = (await db.customSelect('PRAGMA database_list').get())
          .singleWhere((row) => row.read<String>('name') == 'main')
          .read<String>('file');
      final checkpoint = await captureNativeRecoveryCheckpoint('windows-before-installer',
        sourcePath: mainFile, context: {
          'targetVersion': update.version,
          'targetBuild': update.build,
          'targetSha256': update.sha256,
          'targetSize': update.sizeBytes,
        });
      await db.customStatement(
          'INSERT OR REPLACE INTO migration_meta (key,value,updated_at) VALUES (?,?,?)',
          ['windows_update_recovery_checkpoint_v1', checkpoint.split(RegExp(r'[/\\]')).last,
            DateTime.now().toUtc().toIso8601String()]);
    });
    if (await getDownloadedInstallerPath(update) != installerPath) {
      throw StateError('Installer changed while creating the recovery checkpoint.');
    }
    final file = File(verifiedPath);
    status.value = status.value.copyWith(
      installing: true,
      downloading: false,
      clearDownloadProgress: true,
      clearLastError: true,
    );
    await Process.start(
      file.path,
      const <String>[
        '/VERYSILENT',
        '/SUPPRESSMSGBOXES',
        '/NOCANCEL',
        '/SP-',
        '/CLOSEAPPLICATIONS',
        '/RESTARTAPPLICATIONS',
        '/NORESTART',
      ],
      mode: ProcessStartMode.detached,
    );
  }

  Future<String> downloadAndInstall(
    AppUpdateInfo update, {
    void Function(double progress)? onProgress,
  }) async {
    final installerPath = await downloadUpdate(
      update,
      onProgress: onProgress,
    );
    await launchInstaller(installerPath);
    return installerPath;
  }
}

final AppUpdateService _appUpdateServiceSingleton = AppUpdateService();

AppUpdateService? _updateServiceForTesting;

@visibleForTesting
void setAppUpdateServiceForTesting(AppUpdateService? service) {
  _updateServiceForTesting = service;
}

AppUpdateService getAppUpdateService() =>
    _updateServiceForTesting ?? _appUpdateServiceSingleton;

int _compareSemanticVersion(String a, String b) {
  final left = _semanticParts(a);
  final right = _semanticParts(b);
  for (var i = 0; i < 3; i += 1) {
    final diff = left[i].compareTo(right[i]);
    if (diff != 0) return diff;
  }
  return 0;
}

List<int> _semanticParts(String value) {
  final clean = value.split('+').first.trim();
  final parts = clean.split('.');
  return List<int>.generate(
    3,
    (index) => index < parts.length ? int.tryParse(parts[index]) ?? 0 : 0,
  );
}
