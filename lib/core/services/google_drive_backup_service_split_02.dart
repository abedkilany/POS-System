part of 'google_drive_backup_service.dart';

class GoogleDriveBackupService {
  GoogleDriveBackupService._();

  static const String _enabledKey = 'google_drive_backup_enabled_v1';
  static const String _clientIdKey = 'google_drive_backup_client_id_v1';
  static const String _clientSecretKey = 'google_drive_backup_client_secret_v1';
  static const String _folderIdKey = 'google_drive_backup_folder_id_v1';
  static const String _refreshTokenKey = 'google_drive_backup_refresh_token_v1';
  static const String _accessTokenKey = 'google_drive_backup_access_token_v1';
  static const String _accessTokenExpiresAtKey =
      'google_drive_backup_access_token_expires_at_v1';
  static const String _dailyCountKey = 'google_drive_backup_daily_count_v1';
  static const String _weeklyCountKey = 'google_drive_backup_weekly_count_v1';
  static const String _monthlyCountKey = 'google_drive_backup_monthly_count_v1';
  static const String _lastSuccessKey = 'google_drive_backup_last_success_v1';
  static const String _pendingManualOperationKey =
      'google_drive_backup_pending_manual_operation_v1';
  static const int defaultDailyCount = 7;
  static const int defaultWeeklyCount = 4;
  static const int defaultMonthlyCount = 3;
  static const String _scope = 'https://www.googleapis.com/auth/drive.file';
  static const String _defaultClientId =
      '462649203125-beloepij0c32pr231qbn3jm07uss4mr9.apps.googleusercontent.com';
  static const String bundledClientId = String.fromEnvironment(
      'GOOGLE_DRIVE_CLIENT_ID',
      defaultValue: _defaultClientId);
  static const String bundledClientSecret =
      String.fromEnvironment('GOOGLE_DRIVE_CLIENT_SECRET');
  static bool get hasBundledClient => bundledClientId.trim().isNotEmpty;

  static final ValueNotifier<GoogleDriveBackupStatus> status =
      ValueNotifier<GoogleDriveBackupStatus>(const GoogleDriveBackupStatus());

  static bool _isRunning = false;
  static Future<void> _settingsWriteTail = Future<void>.value();
  static Future<String>? _manualOperationIdWrite;
  static const Duration _httpTimeout = Duration(seconds: 30);

  static Future<GoogleDriveBackupSettings> loadSettings() async {
    final savedClientId = LocalDatabaseService.getString(_clientIdKey) ?? '';
    final savedClientSecret = await _readSecretWithLegacyMigration(
      _clientSecretKey,
    );
    final refreshToken = await _readSecretWithLegacyMigration(_refreshTokenKey);
    final accessToken = await _readSecretWithLegacyMigration(_accessTokenKey);
    return GoogleDriveBackupSettings(
      enabled: LocalDatabaseService.getString(_enabledKey) == 'true',
      clientId: savedClientId.trim().isEmpty ? bundledClientId : savedClientId,
      clientSecret: savedClientSecret.trim().isEmpty
          ? bundledClientSecret
          : savedClientSecret,
      folderId: LocalDatabaseService.getString(_folderIdKey) ?? '',
      refreshToken: refreshToken,
      accessToken: accessToken,
      accessTokenExpiresAt: DateTime.tryParse(
          LocalDatabaseService.getString(_accessTokenExpiresAtKey) ?? ''),
      dailyCount: _readPositiveInt(_dailyCountKey, defaultDailyCount),
      weeklyCount: _readPositiveInt(_weeklyCountKey, defaultWeeklyCount),
      monthlyCount: _readPositiveInt(_monthlyCountKey, defaultMonthlyCount),
    );
  }

  static Future<String> _readSecretWithLegacyMigration(String key) async {
    final secure =
        (await LocalDatabaseService.readSecureString(key))?.trim() ?? '';
    if (secure.isNotEmpty) return secure;
    final legacy = (LocalDatabaseService.getString(key) ?? '').trim();
    if (legacy.isEmpty) return '';
    await LocalDatabaseService.setSecureString(key, legacy);
    await LocalDatabaseService.deleteString(key);
    return legacy;
  }

  static DateTime? lastSuccessAt() {
    return DateTime.tryParse(
        LocalDatabaseService.getString(_lastSuccessKey) ?? '');
  }

  static String? pendingManualBackupOperationId() {
    final operationId =
        LocalDatabaseService.getString(_pendingManualOperationKey)?.trim();
    return operationId == null || operationId.isEmpty ? null : operationId;
  }

  static Future<String> prepareManualBackupOperationId(
      {String? requestedOperationId}) async {
    final pending = pendingManualBackupOperationId();
    if (pending != null) {
      if (requestedOperationId != null &&
          requestedOperationId.trim() != pending) {
        throw StateError(
          'A previous Google Drive backup outcome is still unresolved.',
        );
      }
      return pending;
    }
    final inFlight = _manualOperationIdWrite;
    if (inFlight != null) {
      return inFlight;
    }
    final operationId = requestedOperationId?.trim().isNotEmpty == true
        ? requestedOperationId!.trim()
        : 'ventio_backup_${DateTime.now().microsecondsSinceEpoch}_'
            '${Random.secure().nextInt(1 << 32).toRadixString(16)}';
    final write = LocalDatabaseService.setString(
      _pendingManualOperationKey,
      operationId,
    ).then((_) => operationId);
    _manualOperationIdWrite = write;
    try {
      return await write;
    } finally {
      if (identical(_manualOperationIdWrite, write)) {
        _manualOperationIdWrite = null;
      }
    }
  }

  static Future<void> saveSettings(GoogleDriveBackupSettings settings) async {
    final operation = _settingsWriteTail.then((_) => _persistSettings(settings));
    _settingsWriteTail = operation.catchError((Object _) {});
    await operation;
  }

  static Future<void> _persistSettings(
      GoogleDriveBackupSettings settings) async {
    final secretKeys = <String>[
      _clientSecretKey,
      _refreshTokenKey,
      _accessTokenKey,
    ];
    final previousLegacySecrets = <String?>[
      for (final key in secretKeys) LocalDatabaseService.getString(key),
    ];
    final previousSecrets = await Future.wait(
      secretKeys.map(LocalDatabaseService.readSecureString),
    );
    try {
      await LocalDatabaseService.setSecureString(
          _clientSecretKey, settings.clientSecret.trim());
      await LocalDatabaseService.setSecureString(
          _refreshTokenKey, settings.refreshToken.trim());
      await LocalDatabaseService.setSecureString(
          _accessTokenKey, settings.accessToken.trim());
      // Remove legacy plaintext only while scalar settings are still
      // unchanged. If either cleanup or the scalar transaction fails, both
      // the secure and legacy secret preimages can be restored.
      for (final key in secretKeys) {
        await LocalDatabaseService.deleteString(key);
      }
      await LocalDatabaseService.setScalarStringsAtomically(<String, String>{
        _enabledKey: settings.enabled ? 'true' : 'false',
        _clientIdKey: settings.clientId.trim(),
        _folderIdKey: settings.folderId.trim(),
        _accessTokenExpiresAtKey:
            settings.accessTokenExpiresAt?.toIso8601String() ?? '',
        _dailyCountKey: settings.dailyCount.clamp(1, 365).toString(),
        _weeklyCountKey: settings.weeklyCount.clamp(1, 52).toString(),
        _monthlyCountKey: settings.monthlyCount.clamp(1, 24).toString(),
      });
    } catch (error, stackTrace) {
      final rollbackErrors = <Object>[];
      for (var index = 0; index < secretKeys.length; index += 1) {
        try {
          final previous = previousSecrets[index];
          if (previous == null) {
            await LocalDatabaseService.deleteSecureString(secretKeys[index]);
          } else {
            await LocalDatabaseService.setSecureString(
                secretKeys[index], previous);
          }
        } catch (rollbackError) {
          rollbackErrors.add(rollbackError);
        }
        try {
          final previousLegacy = previousLegacySecrets[index];
          if (previousLegacy == null) {
            await LocalDatabaseService.deleteString(secretKeys[index]);
          } else {
            await LocalDatabaseService.setString(
                secretKeys[index], previousLegacy);
          }
        } catch (rollbackError) {
          rollbackErrors.add(rollbackError);
        }
      }
      if (rollbackErrors.isNotEmpty) {
        throw StateError(
          'Google Drive settings write failed and rollback was incomplete: '
          '$error; rollback errors: ${rollbackErrors.join('; ')}',
        );
      }
      Error.throwWithStackTrace(error, stackTrace);
    }
  }

  static Future<void> disconnect() async {
    final settings = await loadSettings();
    await saveSettings(settings.copyWith(
      enabled: false,
      refreshToken: '',
      accessToken: '',
      clearAccessTokenExpiresAt: true,
    ));
  }

  static Future<GoogleDriveAuthorizationChallenge> startAuthorization(
      GoogleDriveBackupSettings settings) async {
    if (kIsWeb) {
      throw UnsupportedError(
          'Google Drive backup authorization is not supported on Web.');
    }
    if (!settings.hasClient) {
      throw StateError('Google Drive Client ID is required.');
    }

    final response = await http.post(
      Uri.parse('https://oauth2.googleapis.com/device/code'),
      headers: const {'Content-Type': 'application/x-www-form-urlencoded'},
      body: <String, String>{
        'client_id': settings.clientId.trim(),
        'scope': _scope,
      },
    ).timeout(_httpTimeout);
    final decoded = _decodeResponse(response);
    return GoogleDriveAuthorizationChallenge(
      deviceCode: decoded['device_code'] as String,
      userCode: decoded['user_code'] as String,
      verificationUrl: (decoded['verification_url'] ??
          decoded['verification_uri']) as String,
      verificationUrlComplete:
          (decoded['verification_url_complete'] ?? '').toString(),
      expiresAt: DateTime.now()
          .add(Duration(seconds: (decoded['expires_in'] as num).toInt())),
      intervalSeconds:
          ((decoded['interval'] as num?)?.toInt() ?? 5).clamp(1, 30).toInt(),
    );
  }

  static Future<GoogleDriveBackupSettings> finishAuthorization(
    GoogleDriveBackupSettings settings,
    GoogleDriveAuthorizationChallenge challenge,
  ) async {
    final decoded = await _requestDeviceToken(settings, challenge);
    final next = settings.copyWith(
      refreshToken:
          (decoded['refresh_token'] as String?) ?? settings.refreshToken,
      accessToken: decoded['access_token'] as String,
      accessTokenExpiresAt: DateTime.now().add(Duration(
          seconds: ((decoded['expires_in'] as num?)?.toInt() ?? 3600) - 60)),
    );
    await saveSettings(next);
    return next;
  }

  static Future<GoogleDriveBackupSettings> connectWithBrowser(
      GoogleDriveBackupSettings settings) async {
    if (kIsWeb) {
      throw UnsupportedError(
          'Browser Google authorization is not supported on Web.');
    }
    if (!settings.hasClient) {
      throw StateError('Google Drive Client ID is required.');
    }
    final challenge = await startAuthorization(settings);
    await GoogleDriveBrowserAuth.openUrl(
      challenge.verificationUrlComplete.isNotEmpty
          ? challenge.verificationUrlComplete
          : challenge.verificationUrl,
    );
    final decoded = await _pollDeviceAuthorization(settings, challenge);
    final next = settings.copyWith(
      refreshToken:
          (decoded['refresh_token'] as String?) ?? settings.refreshToken,
      accessToken: decoded['access_token'] as String,
      accessTokenExpiresAt: DateTime.now().add(Duration(
          seconds: ((decoded['expires_in'] as num?)?.toInt() ?? 3600) - 60)),
    );
    await saveSettings(next);
    return next;
  }

  static Future<GoogleDriveBackupSettings> connectWithServer(
      GoogleDriveBackupSettings settings) async {
    final direct = VpsControlPlaneSettings.load();
    final apiBaseUrl = direct.apiBaseUrl.trim();
    if (apiBaseUrl.isEmpty) {
      throw StateError(
          'Direct API URL is required for Google Drive connection.');
    }
    final sessionId = _randomSessionId();
    final base = VpsControlPlaneSettings.normalizeApiBaseUrl(apiBaseUrl);
    final authUrl = Uri.parse('$base/api/google-drive/auth-start')
        .replace(queryParameters: {'session_id': sessionId});
    await GoogleDriveBrowserAuth.openUrl(authUrl.toString());

    final statusUrl = Uri.parse('$base/api/google-drive/status')
        .replace(queryParameters: {'session_id': sessionId});
    final deadline = DateTime.now().add(const Duration(minutes: 5));
    while (DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(seconds: 2));
      final response = await http.get(statusUrl).timeout(_httpTimeout);
      final decoded = response.body.trim().isEmpty
          ? <String, dynamic>{}
          : jsonDecode(response.body) as Map<String, dynamic>;
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw StateError(decoded['error']?.toString() ??
            'Google Drive connection failed (${response.statusCode}).');
      }
      final status = decoded['status']?.toString() ?? '';
      if (status == 'pending') continue;
      if (status == 'error' || decoded['ok'] == false) {
        throw StateError(
            decoded['error']?.toString() ?? 'Google Drive connection failed.');
      }
      if (status == 'complete') {
        final next = settings.copyWith(
          refreshToken: decoded['refreshToken']?.toString() ?? '',
          accessToken: decoded['accessToken']?.toString() ?? '',
          accessTokenExpiresAt: DateTime.tryParse(
              decoded['accessTokenExpiresAt']?.toString() ?? ''),
        );
        await saveSettings(next);
        return next;
      }
    }
    throw StateError('Google Drive connection timed out.');
  }

  static Future<void> openAuthorizationChallenge(
      GoogleDriveAuthorizationChallenge challenge) {
    return GoogleDriveBrowserAuth.openUrl(
      challenge.verificationUrlComplete.isNotEmpty
          ? challenge.verificationUrlComplete
          : challenge.verificationUrl,
    );
  }

  static Future<GoogleDriveBackupSettings> finishBrowserAuthorization(
    GoogleDriveBackupSettings settings,
    GoogleDriveAuthorizationChallenge challenge,
  ) async {
    final decoded = await _pollDeviceAuthorization(settings, challenge);
    final next = settings.copyWith(
      refreshToken:
          (decoded['refresh_token'] as String?) ?? settings.refreshToken,
      accessToken: decoded['access_token'] as String,
      accessTokenExpiresAt: DateTime.now().add(Duration(
          seconds: ((decoded['expires_in'] as num?)?.toInt() ?? 3600) - 60)),
    );
    await saveSettings(next);
    return next;
  }

  static Future<Map<String, dynamic>> _pollDeviceAuthorization(
    GoogleDriveBackupSettings settings,
    GoogleDriveAuthorizationChallenge challenge,
  ) async {
    var interval = Duration(seconds: challenge.intervalSeconds);
    while (DateTime.now().isBefore(challenge.expiresAt)) {
      await Future<void>.delayed(interval);
      final result = await _requestDeviceTokenRaw(settings, challenge);
      final decoded = result.decoded;
      if (result.isSuccess) {
        return decoded;
      }
      final error = decoded['error']?.toString() ?? '';
      if (error == 'authorization_pending') {
        continue;
      }
      if (error == 'slow_down') {
        interval += const Duration(seconds: 5);
        continue;
      }
      if (error == 'access_denied') {
        throw StateError('Google Drive access was denied.');
      }
      if (error == 'expired_token') {
        throw StateError('Google authorization expired. Try again.');
      }
      final description = decoded['error_description'];
      throw StateError(description?.toString() ??
          (error.isEmpty ? 'Google authorization failed.' : error));
    }
    throw StateError('Google authorization expired. Try again.');
  }

  static Future<Map<String, dynamic>> _requestDeviceToken(
    GoogleDriveBackupSettings settings,
    GoogleDriveAuthorizationChallenge challenge,
  ) async {
    final result = await _requestDeviceTokenRaw(settings, challenge);
    if (result.isSuccess) return result.decoded;
    final description = result.decoded['error_description']?.toString();
    if (description != null && description.isNotEmpty) {
      throw StateError(description);
    }
    final error = result.decoded['error'];
    if (error is Map && error['message'] != null) {
      throw StateError(error['message'].toString());
    }
    if (error != null) {
      if (error.toString() == 'invalid_request' && !settings.hasClientSecret) {
        throw StateError(
            'Google requires the OAuth client secret for this connection. Import Client secret.json once from Developer setup.');
      }
      throw StateError(error.toString());
    }
    throw StateError('Google authorization failed.');
  }

  static Future<_GoogleTokenResponse> _requestDeviceTokenRaw(
    GoogleDriveBackupSettings settings,
    GoogleDriveAuthorizationChallenge challenge,
  ) async {
    final first = await _postDeviceToken(settings, challenge,
        includeSecret: settings.hasClientSecret);
    if (first.isSuccess) return first;
    final error = first.decoded['error']?.toString() ?? '';
    if (error == 'invalid_request' && settings.hasClientSecret) {
      return _postDeviceToken(settings, challenge, includeSecret: false);
    }
    return first;
  }

  static Future<_GoogleTokenResponse> _postDeviceToken(
    GoogleDriveBackupSettings settings,
    GoogleDriveAuthorizationChallenge challenge, {
    required bool includeSecret,
  }) async {
    final body = <String, String>{
      'client_id': settings.clientId.trim(),
      'device_code': challenge.deviceCode,
      'grant_type': 'urn:ietf:params:oauth:grant-type:device_code',
    };
    if (includeSecret && settings.clientSecret.trim().isNotEmpty) {
      body['client_secret'] = settings.clientSecret.trim();
    }
    final response = await http
        .post(
          Uri.parse('https://oauth2.googleapis.com/token'),
          headers: const {'Content-Type': 'application/x-www-form-urlencoded'},
          body: body,
        )
        .timeout(_httpTimeout);
    final decoded = response.body.trim().isEmpty
        ? <String, dynamic>{}
        : jsonDecode(response.body) as Map<String, dynamic>;
    return _GoogleTokenResponse(
      statusCode: response.statusCode,
      decoded: decoded,
    );
  }

  static Future<void> runDueBackup(
    BackupSession store, {
    DateTime? now,
  }) async {
    if (_isRunning || kIsWeb) return;
    if (store.runtime.identity.isClient) return;
    final settings = await loadSettings();
    if (!settings.enabled || !settings.hasClient || !settings.isAuthorized) {
      return;
    }
    final current = now ?? DateTime.now();
    final scheduled =
        DateTime(current.year, current.month, current.day, 2, 15);
    if (await _hasDailyForDate(settings, current)) {
      return;
    }
    if (current.isBefore(scheduled)) {
      return;
    }
    await createBackupNow(
      store,
      settings: settings,
      reason: 'auto',
      now: current,
    );
  }

  static Future<String> createBackupNow(
    BackupSession store, {
    GoogleDriveBackupSettings? settings,
    String reason = 'manual',
    String? operationId,
    DateTime? now,
  }) async {
    if (_isRunning) throw StateError('Google Drive backup is already running.');
    if (kIsWeb) {
      throw UnsupportedError('Google Drive backup is not supported on Web.');
    }
    if (store.runtime.identity.isClient) {
      throw StateError(
          'Google Drive backup is only available on the Host device.');
    }

    _isRunning = true;
    status.value = const GoogleDriveBackupStatus(
        isRunning: true, message: 'Creating Google Drive backup...');
    try {
      final manualOperationId = reason == 'manual'
          ? await prepareManualBackupOperationId(
              requestedOperationId: operationId,
            )
          : operationId?.trim();
      var resolved = settings ?? await loadSettings();
      if (!resolved.hasClient) {
        throw StateError('Google Drive Client ID is required.');
      }
      if (!resolved.isAuthorized) {
        throw StateError('Google Drive is not authorized yet.');
      }

      final token = await _accessToken(resolved);
      resolved = await loadSettings();
      if (manualOperationId != null) {
        final reconciledId =
            await _findBackupByOperationId(token, manualOperationId);
        if (reconciledId != null) {
          final completedAt = DateTime.now();
          await LocalDatabaseService.setString(
              _lastSuccessKey, completedAt.toIso8601String());
          await LocalDatabaseService.deleteString(_pendingManualOperationKey);
          status.value = GoogleDriveBackupStatus(
            lastSuccessAt: completedAt,
            message: 'Google Drive backup completed.',
          );
          return reconciledId;
        }
      }
      final folderId = await _ensureRootFolder(token, resolved);
      if (folderId != resolved.folderId.trim()) {
        resolved = resolved.copyWith(folderId: folderId);
        await saveSettings(resolved);
      }

      final generatedAt = now ?? DateTime.now();
      status.value = const GoogleDriveBackupStatus(
          isRunning: true, message: 'Compressing backup...');
      final recoverySecret = store.runtime.identity.recoveryKey.trim();
      if (recoverySecret.length < 8) {
        throw StateError(
          'A valid Store Recovery Key is required before encrypted automatic backups can run.',
        );
      }
      final encryptedBackup =
          await store.recovery.exportEncryptedBackupJson(recoverySecret);
      final bytes = await compute(
        _buildZipBytesInIsolate,
        <String, String>{
          'backupJson': encryptedBackup,
          'generatedAt': generatedAt.toIso8601String(),
          'reason': reason,
        },
      );
      final fileName = reason == 'manual'
          ? 'ventio_manual_${_dateTimeStamp(generatedAt)}.vtb'
          : 'ventio_daily_${_dateStamp(generatedAt)}.vtb';
      final category = reason == 'manual' ? 'Backup now' : 'Daily';
      final categoryFolderId =
          await _ensureFolder(token, category, parentId: folderId);

      status.value = const GoogleDriveBackupStatus(
          isRunning: true, message: 'Uploading to Google Drive...');
      final uploadedId =
          await _uploadFile(
        token,
        categoryFolderId,
        fileName,
        bytes,
        operationId: manualOperationId,
      );

      if (reason != 'manual') {
        final weeklyId =
            await _ensureFolder(token, 'Weekly', parentId: folderId);
        final monthlyId =
            await _ensureFolder(token, 'Monthly', parentId: folderId);
        final weekName = 'ventio_weekly_${_weekStamp(generatedAt)}.vtb';
        final monthName =
            'ventio_monthly_${generatedAt.year.toString().padLeft(4, '0')}_${generatedAt.month.toString().padLeft(2, '0')}.vtb';
        if (!await _fileExists(token, weeklyId, weekName)) {
          await _uploadFile(token, weeklyId, weekName, bytes);
        }
        if (!await _fileExists(token, monthlyId, monthName)) {
          await _uploadFile(token, monthlyId, monthName, bytes);
        }
        await _trimBackups(token, categoryFolderId, resolved.dailyCount);
        await _trimBackups(token, weeklyId, resolved.weeklyCount);
        await _trimBackups(token, monthlyId, resolved.monthlyCount);
      }

      await LocalDatabaseService.setString(
          _lastSuccessKey, generatedAt.toIso8601String());
      if (manualOperationId != null) {
        await LocalDatabaseService.deleteString(_pendingManualOperationKey);
      }
      status.value = GoogleDriveBackupStatus(
          lastSuccessAt: generatedAt,
          message: 'Google Drive backup completed.');
      return uploadedId;
    } catch (error) {
      status.value = GoogleDriveBackupStatus(
          lastError: error.toString(), message: 'Google Drive backup failed.');
      rethrow;
    } finally {
      _isRunning = false;
      Timer(const Duration(seconds: 5), () {
        if (!status.value.isRunning) {
          status.value = GoogleDriveBackupStatus(
              lastSuccessAt: status.value.lastSuccessAt);
        }
      });
    }
  }

  static Future<List<GoogleDriveBackupFile>> listBackupFiles({
    GoogleDriveBackupSettings? settings,
  }) async {
    final resolved = settings ?? await loadSettings();
    if (!resolved.isAuthorized) {
      throw StateError('Google Drive is not authorized yet.');
    }
    final token = await _accessToken(resolved);
    final rootFolderId = resolved.folderId.trim();
    if (rootFolderId.isEmpty) return const <GoogleDriveBackupFile>[];

    final backups = <GoogleDriveBackupFile>[];
    for (final category in const ['Backup now', 'Daily', 'Weekly', 'Monthly']) {
      final folderId =
          await _findFolder(token, category, parentId: rootFolderId);
      if (folderId == null) continue;
      final query =
          "'$folderId' in parents and trashed = false and name contains '.vtb'";
      final list = await _driveGet(token, 'files', <String, String>{
        'q': query,
        'fields': 'files(id,name,createdTime,size)',
        'pageSize': '1000',
        'orderBy': 'createdTime desc',
      });
      for (final raw in (list['files'] as List?) ?? const []) {
        final file = Map<String, dynamic>.from(raw as Map);
        backups.add(GoogleDriveBackupFile(
          id: file['id']?.toString() ?? '',
          name: file['name']?.toString() ?? 'backup.vtb',
          category: category,
          createdAt: DateTime.tryParse(file['createdTime']?.toString() ?? ''),
          sizeBytes: int.tryParse(file['size']?.toString() ?? ''),
        ));
      }
    }
    backups.removeWhere((file) => file.id.trim().isEmpty);
    backups.sort((a, b) {
      final aTime = a.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
      final bTime = b.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
      return bTime.compareTo(aTime);
    });
    return backups;
  }

  static Future<List<int>> downloadBackupFile(
    GoogleDriveBackupFile file, {
    GoogleDriveBackupSettings? settings,
  }) async {
    final resolved = settings ?? await loadSettings();
    if (!resolved.isAuthorized) {
      throw StateError('Google Drive is not authorized yet.');
    }
    final token = await _accessToken(resolved);
    final response = await http.get(
      Uri.https('www.googleapis.com', '/drive/v3/files/${file.id}', {
        'alt': 'media',
      }),
      headers: <String, String>{'Authorization': 'Bearer $token'},
    ).timeout(_httpTimeout);
    if (response.statusCode >= 200 && response.statusCode < 300) {
      return response.bodyBytes;
    }
    final body = response.body.trim();
    if (body.isNotEmpty) {
      try {
        final decoded = jsonDecode(body) as Map<String, dynamic>;
        final error = decoded['error'];
        if (error is Map && error['message'] != null) {
          final message = error['message'].toString();
          throw StateError(message);
        }
      } on FormatException {
        // Fall through to the generic status-code message below.
      }
    }
    throw StateError('Google Drive download failed (${response.statusCode}).');
  }

  static Future<String> _accessToken(GoogleDriveBackupSettings settings) async {
    final expiresAt = settings.accessTokenExpiresAt;
    if (settings.accessToken.trim().isNotEmpty &&
        expiresAt != null &&
        expiresAt.isAfter(DateTime.now().add(const Duration(minutes: 2)))) {
      return settings.accessToken.trim();
    }
    if (settings.refreshToken.trim().isEmpty) {
      throw StateError(
          'Google Drive authorization expired. Connect Google Drive again.');
    }
    final direct = VpsControlPlaneSettings.load();
    if (direct.apiBaseUrl.trim().isNotEmpty &&
        settings.clientSecret.trim().isEmpty) {
      final base =
          VpsControlPlaneSettings.normalizeApiBaseUrl(direct.apiBaseUrl);
      final response = await http
          .post(
            Uri.parse('$base/api/google-drive/refresh'),
            headers: const {'Content-Type': 'application/json; charset=utf-8'},
            body: jsonEncode({'refreshToken': settings.refreshToken.trim()}),
          )
          .timeout(_httpTimeout);
      final decoded = response.body.trim().isEmpty
          ? <String, dynamic>{}
          : jsonDecode(response.body) as Map<String, dynamic>;
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw StateError(decoded['error']?.toString() ??
            'Google Drive token refresh failed.');
      }
      final next = settings.copyWith(
        accessToken: decoded['accessToken']?.toString() ?? '',
        accessTokenExpiresAt: DateTime.tryParse(
            decoded['accessTokenExpiresAt']?.toString() ?? ''),
      );
      await saveSettings(next);
      return next.accessToken;
    }
    final body = <String, String>{
      'client_id': settings.clientId.trim(),
      'refresh_token': settings.refreshToken.trim(),
      'grant_type': 'refresh_token',
    };
    final response = await http
        .post(
          Uri.parse('https://oauth2.googleapis.com/token'),
          headers: const {'Content-Type': 'application/x-www-form-urlencoded'},
          body: body,
        )
        .timeout(_httpTimeout);
    var decoded = response.body.trim().isEmpty
        ? <String, dynamic>{}
        : jsonDecode(response.body) as Map<String, dynamic>;
    if ((response.statusCode < 200 || response.statusCode >= 300) &&
        decoded['error']?.toString() == 'invalid_request' &&
        settings.clientSecret.trim().isNotEmpty) {
      body['client_secret'] = settings.clientSecret.trim();
      final retry = await http
          .post(
            Uri.parse('https://oauth2.googleapis.com/token'),
            headers: const {
              'Content-Type': 'application/x-www-form-urlencoded'
            },
            body: body,
          )
          .timeout(_httpTimeout);
      decoded = _decodeResponse(retry);
    } else if (response.statusCode < 200 || response.statusCode >= 300) {
      decoded = _decodeResponse(response);
    }
    final next = settings.copyWith(
      accessToken: decoded['access_token'] as String,
      accessTokenExpiresAt: DateTime.now().add(Duration(
          seconds: ((decoded['expires_in'] as num?)?.toInt() ?? 3600) - 60)),
    );
    await saveSettings(next);
    return next.accessToken;
  }

  static Future<String> _ensureFolder(String token, String name,
      {String? parentId}) async {
    final existing = await _findFolder(token, name, parentId: parentId);
    if (existing != null) return existing;
    final metadata = <String, Object?>{
      'name': name,
      'mimeType': 'application/vnd.google-apps.folder',
      if (parentId != null) 'parents': <String>[parentId],
    };
    final created = await _drivePostJson(token, 'files', metadata,
        query: const {'fields': 'id'});
    return created['id'] as String;
  }

  static Future<String> _ensureRootFolder(
      String token, GoogleDriveBackupSettings settings) async {
    final savedFolderId = settings.folderId.trim();
    if (savedFolderId.isNotEmpty &&
        await _folderIdExists(token, savedFolderId)) {
      return savedFolderId;
    }
    return _ensureFolder(token, 'Ventio Backups');
  }

  static Future<bool> _folderIdExists(String token, String folderId) async {
    final response = await http.get(
      Uri.https('www.googleapis.com',
          '/drive/v3/files/$folderId', const <String, String>{
        'fields': 'id,mimeType,trashed',
      }),
      headers: <String, String>{'Authorization': 'Bearer $token'},
    ).timeout(_httpTimeout);
    if (response.statusCode == 404) return false;
    final decoded = _decodeResponse(response);
    return decoded['mimeType'] == 'application/vnd.google-apps.folder' &&
        decoded['trashed'] != true;
  }

  static Future<String?> _findFolder(String token, String name,
      {String? parentId}) async {
    final escapedName = _driveQueryEscape(name);
    final parent = parentId == null ? '' : " and '$parentId' in parents";
    final query =
        "mimeType = 'application/vnd.google-apps.folder' and name = '$escapedName' and trashed = false$parent";
    final list = await _driveGet(token, 'files', <String, String>{
      'q': query,
      'fields': 'files(id,name)',
      'pageSize': '1',
    });
    final files = (list['files'] as List?) ?? const [];
    if (files.isNotEmpty) {
      return (files.first as Map)['id'] as String;
    }
    return null;
  }

  static Future<bool> _fileExists(
      String token, String folderId, String name) async {
    final query =
        "name = '${_driveQueryEscape(name)}' and '$folderId' in parents and trashed = false";
    final list = await _driveGet(token, 'files', <String, String>{
      'q': query,
      'fields': 'files(id)',
      'pageSize': '1',
    });
    return ((list['files'] as List?) ?? const []).isNotEmpty;
  }

  static Future<bool> _hasDailyForDate(
      GoogleDriveBackupSettings settings, DateTime date) async {
    try {
      final token = await _accessToken(settings);
      final folderId = await _ensureRootFolder(token, settings);
      if (folderId != settings.folderId.trim()) {
        await saveSettings(settings.copyWith(folderId: folderId));
      }
      final dailyId = await _ensureFolder(token, 'Daily', parentId: folderId);
      return _fileExists(
          token, dailyId, 'ventio_daily_${_dateStamp(date)}.vtb');
    } catch (_) {
      return false;
    }
  }

  static Future<String> _uploadFile(
      String token, String folderId, String fileName, List<int> bytes,
      {String? operationId}) async {
    final boundary = 'ventio_${DateTime.now().microsecondsSinceEpoch}';
    final metadata = jsonEncode(<String, Object?>{
      'name': fileName,
      'parents': <String>[folderId],
      if (operationId != null && operationId.trim().isNotEmpty)
        'appProperties': <String, String>{
          'ventioBackupOperationId': operationId.trim(),
        },
    });
    final body = <int>[
      ...utf8.encode(
          '--$boundary\r\nContent-Type: application/json; charset=UTF-8\r\n\r\n$metadata\r\n'),
      ...utf8.encode('--$boundary\r\nContent-Type: application/zip\r\n\r\n'),
      ...bytes,
      ...utf8.encode('\r\n--$boundary--\r\n'),
    ];
    final response = await http
        .post(
          Uri.parse(
              'https://www.googleapis.com/upload/drive/v3/files?uploadType=multipart&fields=id'),
          headers: <String, String>{
            'Authorization': 'Bearer $token',
            'Content-Type': 'multipart/related; boundary=$boundary',
          },
          body: body,
        )
        .timeout(_httpTimeout);
    return _decodeResponse(response)['id'] as String;
  }

  static Future<void> _trimBackups(
      String token, String folderId, int keep) async {
    final query =
        "'$folderId' in parents and trashed = false and name contains '.vtb'";
    final list = await _driveGet(token, 'files', <String, String>{
      'q': query,
      'fields': 'files(id,name,createdTime)',
      'pageSize': '1000',
      'orderBy': 'createdTime desc',
    });
    final files =
        List<Map<String, dynamic>>.from((list['files'] as List?) ?? const []);
    final limit = keep.clamp(1, 1000).toInt();
    for (final file in files.skip(limit)) {
      await http.delete(
        Uri.parse('https://www.googleapis.com/drive/v3/files/${file['id']}'),
        headers: <String, String>{'Authorization': 'Bearer $token'},
      ).timeout(_httpTimeout);
    }
  }

  static Future<String?> _findBackupByOperationId(
      String token, String operationId) async {
    final query =
        "appProperties has { key='ventioBackupOperationId' and value='${_driveQueryEscape(operationId)}' } and trashed = false";
    final result = await _driveGet(token, 'files', <String, String>{
      'q': query,
      'fields': 'files(id,name,createdTime)',
      'pageSize': '10',
      'orderBy': 'createdTime desc',
    });
    final files = (result['files'] as List?) ?? const [];
    if (files.isEmpty) return null;
    return (files.first as Map)['id']?.toString();
  }

  static Future<Map<String, dynamic>> _driveGet(
      String token, String path, Map<String, String> query) async {
    final response = await http.get(
      Uri.https('www.googleapis.com', '/drive/v3/$path', query),
      headers: <String, String>{'Authorization': 'Bearer $token'},
    ).timeout(_httpTimeout);
    return _decodeResponse(response);
  }

  static Future<Map<String, dynamic>> _drivePostJson(
    String token,
    String path,
    Map<String, Object?> body, {
    Map<String, String> query = const {},
  }) async {
    final response = await http
        .post(
          Uri.https('www.googleapis.com', '/drive/v3/$path', query),
          headers: <String, String>{
            'Authorization': 'Bearer $token',
            'Content-Type': 'application/json; charset=utf-8',
          },
          body: jsonEncode(body),
        )
        .timeout(_httpTimeout);
    return _decodeResponse(response);
  }

  static Map<String, dynamic> _decodeResponse(http.Response response) {
    final decoded = response.body.trim().isEmpty
        ? <String, dynamic>{}
        : jsonDecode(response.body) as Map<String, dynamic>;
    if (response.statusCode >= 200 && response.statusCode < 300) {
      return decoded;
    }
    final error = decoded['error'];
    if (error is Map && error['message'] != null) {
      throw StateError(error['message'].toString());
    }
    if (error is String) {
      throw StateError(error);
    }
    throw StateError('Google Drive request failed (${response.statusCode}).');
  }

  static int _readPositiveInt(String key, int fallback) {
    final value = int.tryParse(LocalDatabaseService.getString(key) ?? '');
    if (value == null || value <= 0) return fallback;
    return value;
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
    if (woy < 1) return _isoWeekNumber(DateTime(date.year - 1, 12, 31));
    if (woy == 53 && DateTime(date.year, 12, 31).weekday < DateTime.thursday) {
      return 1;
    }
    return woy;
  }

  static String _driveQueryEscape(String value) =>
      value.replaceAll(r'\', r'\\').replaceAll("'", r"\'");

  static String _randomSessionId() {
    final random = Random.secure();
    final bytes = List<int>.generate(32, (_) => random.nextInt(256));
    return base64UrlEncode(bytes).replaceAll('=', '');
  }
}
