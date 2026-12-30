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
  static const String _dispatchedManualOperationKey =
      'google_drive_backup_dispatched_manual_operation_v1';
  static const int _manualOperationVisibilityChecks = 8;
  static const Duration _manualOperationVisibilityDelay =
      Duration(milliseconds: 250);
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
  static Future<String>? _manualOperationIdWrite;
  static const Duration _httpTimeout = Duration(seconds: 30);

  static const _settingsRecoveryKey = 'google_drive_settings_recovery_v1';
  static Future<void> _settingsTail = Future<void>.value();

  static Future<T> _serializeSettings<T>(Future<T> Function() action) async {
    final previous = _settingsTail;
    final finished = Completer<void>();
    _settingsTail = finished.future;
    await previous;
    try {
      return await action();
    } finally {
      finished.complete();
    }
  }

  static bool get requiresSettingsRecovery =>
      LocalDatabaseService.getString(_settingsRecoveryKey) == 'true';

  // Explicit local recovery requires reauthorization; it is not remote revocation.
  static Future<void> recoverDisconnectedSettings() => _serializeSettings(() async {
    if (!requiresSettingsRecovery) return;
    await _saveSettings(GoogleDriveBackupSettings(
      enabled: false,
      clientId: LocalDatabaseService.getString(_clientIdKey) ?? bundledClientId,
      clientSecret: '',
      folderId: LocalDatabaseService.getString(_folderIdKey) ?? '',
      refreshToken: '',
      accessToken: '',
      accessTokenExpiresAt: null,
      dailyCount: _readPositiveInt(_dailyCountKey, defaultDailyCount),
      weeklyCount: _readPositiveInt(_weeklyCountKey, defaultWeeklyCount),
      monthlyCount: _readPositiveInt(_monthlyCountKey, defaultMonthlyCount),
    ));
  });

  static Future<GoogleDriveBackupSettings> loadSettings() =>
      _serializeSettings(_loadSettings);

  static Future<GoogleDriveBackupSettings> _loadSettings() async {
    if (LocalDatabaseService.getString(_settingsRecoveryKey) == 'true') {
      throw StateError('Google Drive credentials require recovery before use.');
    }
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
        (await LocalDatabaseService.readSecureStringStrict(key))?.trim() ?? '';
    if (secure.isNotEmpty) {
      if (LocalDatabaseService.getString(key) != null) {
        await LocalDatabaseService.deleteString(key);
      }
      return secure;
    }
    final legacy = (LocalDatabaseService.getString(key) ?? '').trim();
    if (legacy.isEmpty) return '';
    await LocalDatabaseService.setSecureStringStrict(key, legacy);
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

  static String? _dispatchedManualBackupOperationId() {
    final operationId =
        LocalDatabaseService.getString(_dispatchedManualOperationKey)?.trim();
    return operationId == null || operationId.isEmpty ? null : operationId;
  }

  static Future<void> _clearManualBackupReceipt() async {
    await LocalDatabaseService.setScalarStringsAtomically(
      <String, String>{
        _dispatchedManualOperationKey: '',
        _pendingManualOperationKey: '',
      },
    );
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
    if (inFlight != null) return inFlight;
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

  static Future<void> saveSettings(GoogleDriveBackupSettings settings) =>
      _serializeSettings(() => _saveSettings(settings));

  static Future<void> _saveSettings(GoogleDriveBackupSettings settings) async {
    final secrets = <String, String>{
      _clientSecretKey: settings.clientSecret.trim(),
      _refreshTokenKey: settings.refreshToken.trim(),
      _accessTokenKey: settings.accessToken.trim(),
    };
    // Migrate any old plaintext before staging the operation. Rollback
    // restores only secure storage; legacy plaintext is never recreated.
    final before = <String, String>{};
    for (final key in secrets.keys) {
      before[key] = await _readSecretWithLegacyMigration(key);
    }
    // A process death between secure and SQLite commits must fail closed.
    final alreadyNeedsRecovery =
        LocalDatabaseService.getString(_settingsRecoveryKey) == 'true';
    await LocalDatabaseService.setString(_settingsRecoveryKey, 'true');
    final attempted = <String>[];
    try {
      for (final entry in secrets.entries) {
        attempted.add(entry.key);
        await LocalDatabaseService.setSecureStringStrict(entry.key, entry.value);
      }
      await LocalDatabaseService.setScalarStringsAtomically(<String, String>{
        _enabledKey: settings.enabled ? 'true' : 'false',
        _clientIdKey: settings.clientId.trim(),
        _folderIdKey: settings.folderId.trim(),
        _accessTokenExpiresAtKey: settings.accessTokenExpiresAt?.toIso8601String() ?? '',
        _dailyCountKey: settings.dailyCount.clamp(1, 365).toString(),
        _weeklyCountKey: settings.weeklyCount.clamp(1, 52).toString(),
        _monthlyCountKey: settings.monthlyCount.clamp(1, 24).toString(),
        _settingsRecoveryKey: 'false',
      });
    } catch (error) {
      var restored = true;
      for (final key in attempted.reversed) {
        try {
          await LocalDatabaseService.setSecureStringStrict(key, before[key]!);
        } catch (_) {
          restored = false;
        }
      }
      if (restored && !alreadyNeedsRecovery && LocalDatabaseService.isSqliteAuthoritative) {
        await LocalDatabaseService.setString(_settingsRecoveryKey, 'false');
      }
      // Never expose a mixed configuration after ambiguous recovery.
      rethrow;
    }
  }

  static Future<void> disconnect() => _serializeSettings(() async {
    final settings = await _loadSettings();
    await _saveSettings(settings.copyWith(
      enabled: false,
      refreshToken: '',
      accessToken: '',
      clearAccessTokenExpiresAt: true,
    ));
  });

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

  static Future<void> runDueBackup(BackupSession store, {DateTime? now}) async {
    if (_isRunning || kIsWeb || store.runtime.identity.isClient) return;
    final dueAt = now ?? DateTime.now();
    final scheduled = DateTime(dueAt.year, dueAt.month, dueAt.day, 2, 15);
    if (dueAt.isBefore(scheduled)) return;
    final settings = await loadSettings();
    if (_isRunning || !settings.enabled || !settings.hasClient || !settings.isAuthorized) {
      return;
    }
    await createBackupNow(store, settings: settings, reason: 'auto', now: dueAt);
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
              requestedOperationId: operationId)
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
      if (manualOperationId != null &&
          _dispatchedManualBackupOperationId() == manualOperationId) {
        final reconciledId = await _findBackupByOperationIdEventually(
          token,
          manualOperationId,
        );
        if (reconciledId != null) {
          final completedAt = now ?? DateTime.now();
          await LocalDatabaseService.setString(
              _lastSuccessKey, completedAt.toIso8601String());
          await _clearManualBackupReceipt();
          status.value = GoogleDriveBackupStatus(
            lastSuccessAt: completedAt,
            message: 'Google Drive backup completed.',
          );
          return reconciledId;
        }
        // Dispatch may have succeeded even when provider search is temporarily
        // empty. Keep the durable request unresolved; a same-intent retry may
        // reconcile later, but must never issue a duplicate upload here.
        throw StateError(
          'Google Drive has not confirmed the previous backup operation yet. Its outcome remains uncertain; retry the same operation later to reconcile it.',
        );
      }
      final folderId = await _ensureRootFolder(token, resolved);
      if (folderId != resolved.folderId.trim()) {
        resolved = resolved.copyWith(folderId: folderId);
        await saveSettings(resolved);
      }

      final backupAt = now ?? DateTime.now();
      final automatic = reason != 'manual';
      final fileName = automatic
          ? 'ventio_daily_${_dateStamp(backupAt)}.vtb'
          : 'ventio_manual_${_dateTimeStamp(backupAt)}.vtb';
      final categoryFolderId = await _ensureFolder(
          token, automatic ? 'Daily' : 'Backup now', parentId: folderId);
      final weeklyId = automatic
          ? await _ensureFolder(token, 'Weekly', parentId: folderId)
          : null;
      final monthlyId = automatic
          ? await _ensureFolder(token, 'Monthly', parentId: folderId)
          : null;
      final weekName = 'ventio_weekly_${_weekStamp(backupAt)}.vtb';
      final monthName =
          'ventio_monthly_${backupAt.year.toString().padLeft(4, '0')}_${backupAt.month.toString().padLeft(2, '0')}.vtb';

      // Reconcile every cadence before generating or dispatching a replacement.
      // A provider lookup error is not evidence that an upload is absent.
      final priorDaily = automatic
          ? await _findFileId(token, categoryFolderId, fileName)
          : null;
      final priorWeekly = weeklyId == null
          ? null : await _findFileId(token, weeklyId, weekName);
      final priorMonthly = monthlyId == null
          ? null : await _findFileId(token, monthlyId, monthName);
      final allPresent = automatic && priorDaily != null &&
          priorWeekly != null && priorMonthly != null;
      final priorSuccess = lastSuccessAt();
      if (allPresent && priorSuccess != null &&
          _dateStamp(priorSuccess) == _dateStamp(backupAt)) {
        status.value = GoogleDriveBackupStatus(
            lastSuccessAt: priorSuccess, message: 'Google Drive backup completed.');
        return priorDaily!;
      }

      var uploadedId = priorDaily;
      if (!allPresent) {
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
            'generatedAt': backupAt.toIso8601String(),
            'reason': reason,
          },
        );
        status.value = const GoogleDriveBackupStatus(
            isRunning: true, message: 'Uploading to Google Drive...');
        if (manualOperationId != null) {
          // Persist dispatch intent before crossing the provider boundary. If
          // the response is lost or the process exits, a retry waits for the
          // same provider receipt to become visible before considering upload.
          await LocalDatabaseService.setString(
            _dispatchedManualOperationKey,
            manualOperationId,
          );
        }
        uploadedId ??= await _uploadFile(
          token,
          categoryFolderId,
          fileName,
          bytes,
          operationId: manualOperationId,
        );
        if (weeklyId != null && priorWeekly == null) {
          await _uploadFile(token, weeklyId, weekName, bytes);
        }
        if (monthlyId != null && priorMonthly == null) {
          await _uploadFile(token, monthlyId, monthName, bytes);
        }
      }
      if (weeklyId != null && monthlyId != null) {
        await _trimBackups(token, categoryFolderId, resolved.dailyCount);
        await _trimBackups(token, weeklyId, resolved.weeklyCount);
        await _trimBackups(token, monthlyId, resolved.monthlyCount);
      }
      await LocalDatabaseService.setString(
          _lastSuccessKey, backupAt.toIso8601String());
      if (manualOperationId != null) {
        await _clearManualBackupReceipt();
      }
      status.value = GoogleDriveBackupStatus(
          lastSuccessAt: backupAt, message: 'Google Drive backup completed.');
      return uploadedId!;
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

  static Future<void> _saveRefreshedTokens(
      GoogleDriveBackupSettings expected, GoogleDriveBackupSettings refreshed) =>
      _serializeSettings(() async {
        final current = await _loadSettings();
        if (current.clientId != expected.clientId ||
            current.clientSecret != expected.clientSecret ||
            current.refreshToken != expected.refreshToken ||
            current.accessToken != expected.accessToken) {
          throw StateError('Google Drive credentials changed during refresh.');
        }
        await _saveSettings(current.copyWith(
          accessToken: refreshed.accessToken,
          accessTokenExpiresAt: refreshed.accessTokenExpiresAt,
        ));
      });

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
      await _saveRefreshedTokens(settings, next);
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
    await _saveRefreshedTokens(settings, next);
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

  static Future<String?> _findFileId(
      String token, String folderId, String name) async {
    final query =
        "name = '${_driveQueryEscape(name)}' and '$folderId' in parents and trashed = false";
    final list = await _driveGet(token, 'files', <String, String>{
      'q': query,
      'fields': 'files(id)',
      'pageSize': '1',
    });
    final files = (list['files'] as List?) ?? const [];
    return files.isEmpty ? null : (files.first as Map)['id'] as String;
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

  static Future<String?> _findBackupByOperationIdEventually(
    String token,
    String operationId,
  ) async {
    for (var check = 0; check < _manualOperationVisibilityChecks; check += 1) {
      final fileId = await _findBackupByOperationId(token, operationId);
      if (fileId != null) return fileId;
      if (check + 1 < _manualOperationVisibilityChecks) {
        await Future<void>.delayed(_manualOperationVisibilityDelay);
      }
    }
    return null;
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
