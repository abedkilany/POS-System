part of 'app_store.dart';

extension _AppStoreIdentityUsersAuthentication on AppStore {
  void _restoreActiveUser() {
    if (_isSuspendedByHost) {
      _activeUser = null;
      _rememberLogin = false;
      return;
    }
    if (!_rememberLogin) {
      _activeUser = null;
      return;
    }
    final activeId = LocalDatabaseService.getString(AppStore._activeUserKey);
    if (activeId == null || activeId.isEmpty) return;
    for (final user in _users) {
      if (user.id == activeId && user.isActive) {
        _activeUser = user;
        return;
      }
    }
  }

  bool _isLoginTemporarilyBlocked(String normalizedUsername) {
    final now = DateTime.now();
    final blockedUntil = _loginBlockedUntil[normalizedUsername];
    if (blockedUntil == null) return false;
    if (blockedUntil.isAfter(now)) return true;
    _loginBlockedUntil.remove(normalizedUsername);
    _failedLoginAttempts.remove(normalizedUsername);
    return false;
  }

  void _registerLoginFailure(
    String normalizedUsername, {
    required String reason,
  }) {
    final now = DateTime.now();
    final cutoff = now.subtract(const Duration(minutes: 5));
    final attempts = _failedLoginAttempts.putIfAbsent(
      normalizedUsername,
      () => <DateTime>[],
    )
      ..removeWhere((item) => item.isBefore(cutoff))
      ..add(now);
    final lockTriggered = attempts.length >= 5;
    if (lockTriggered) {
      _loginBlockedUntil[normalizedUsername] =
          now.add(const Duration(seconds: 30));
      attempts.clear();
    }
    unawaited(AuditLogger.record(
      entityType: 'authentication',
      entityId: normalizedUsername,
      action: lockTriggered ? 'login_locked' : 'login_failed',
      summary: lockTriggered
          ? 'Login temporarily rate limited'
          : 'Login attempt failed',
      details: 'reason=$reason',
      storeId: appIdentity.storeId,
      branchId: appIdentity.branchId,
      sessionId: _deviceId,
      traceId: _deviceId,
      deviceId: _deviceId,
      sourceModule: 'security',
      isImportant: true,
    ));
  }

  Future<bool> login(
    String username,
    String password, {
    bool remember = false,
  }) async {
    if (_isSuspendedByHost) return false;
    final normalized = username.trim().toLowerCase();
    if (_isLoginTemporarilyBlocked(normalized)) {
      unawaited(AppLogger.warning(
        area: 'login',
        action: 'login_rate_limited',
        message: 'Login attempt blocked by local rate limit.',
        details: 'username=$normalized',
        storeId: appIdentity.storeId,
        branchId: appIdentity.branchId,
        devicePlatform: appIdentity.platform.name,
        deviceModel: appIdentity.deviceName.isNotEmpty
            ? appIdentity.deviceName
            : _deviceId,
        isImportant: true,
      ));
      return false;
    }
    final activeMatches = _users
        .where(
          (user) =>
              user.username.trim().toLowerCase() == normalized && user.isActive,
        )
        .toList();
    if (activeMatches.length > 1) {
      // Security conflict: never guess which duplicated username should log in.
      unawaited(
        AppLogger.warning(
          area: 'login',
          action: 'login_conflict',
          message: 'Duplicate active username prevented login.',
          details: 'username=$normalized count=${activeMatches.length}',
          storeId: appIdentity.storeId,
          branchId: appIdentity.branchId,
          devicePlatform: appIdentity.platform.name,
          deviceModel: appIdentity.deviceName.isNotEmpty
              ? appIdentity.deviceName
              : _deviceId,
          isImportant: true,
        ),
      );
      _registerLoginFailure(normalized, reason: 'duplicate_active_username');
      return false;
    }
    for (var index = 0; index < _users.length; index++) {
      final user = _users[index];
      if (user.username.trim().toLowerCase() != normalized || !user.isActive) {
        continue;
      }
      if (!await _verifyPasswordAsync(password, user.passwordHash)) {
        unawaited(
          AppLogger.warning(
            area: 'login',
            action: 'login_failed',
            message: 'Invalid credentials.',
            details: 'username=$normalized',
            storeId: appIdentity.storeId,
            branchId: appIdentity.branchId,
            devicePlatform: appIdentity.platform.name,
            deviceModel: appIdentity.deviceName.isNotEmpty
                ? appIdentity.deviceName
                : _deviceId,
            isImportant: true,
          ),
        );
        _registerLoginFailure(normalized, reason: 'invalid_credentials');
        return false;
      }
      _failedLoginAttempts.remove(normalized);
      _loginBlockedUntil.remove(normalized);
      final updated = user.copyWith(lastLoginAt: DateTime.now());
      // Login is a session boundary. Persist it before returning so an
      // immediate restart or database refresh cannot observe a half-written
      // user/session state. Keep the in-memory session unpublished until the
      // durable user row and both session keys commit together.
      if (LocalDatabaseService.isSqliteAuthoritative &&
          SqliteMigrationManager.database != null) {
        final db = SqliteMigrationManager.database!;
        final candidateUsers = List<AppUser>.from(_users)..[index] = updated;
        try {
          await LocalDatabaseService.runSqliteAuthoritativeTransaction(() async {
            await LocalDatabaseService.setString(
              AppStore._rememberLoginKey,
              remember ? 'true' : 'false',
            );
            await LocalDatabaseService.setString(
              AppStore._activeUserKey,
              remember ? updated.id : '',
            );
            await BusinessSqliteStore.saveKeyJson(
              db,
              AppStore._usersKey,
              jsonEncode(candidateUsers.map((item) => item.toJson()).toList()),
            );
          });
        } catch (_) {
          await LocalDatabaseService.refreshSqliteMirrorAfterRollback();
          rethrow;
        }
      } else {
        await LocalDatabaseService.setString(
          AppStore._rememberLoginKey,
          remember ? 'true' : 'false',
        );
        await LocalDatabaseService.setString(
          AppStore._activeUserKey,
          remember ? updated.id : '',
        );
        final previous = _users[index];
        _users[index] = updated;
        try {
          await _saveRolesAndUsers();
        } catch (_) {
          _users[index] = previous;
          rethrow;
        }
      }
      _users[index] = updated;
      _clearSensitiveActionAuthorization();
      _activeUser = updated;
      _rememberLogin = remember;
      notifyListeners();
      unawaited(
        AppLogger.info(
          area: 'login',
          action: 'login_success',
          message: 'User logged in successfully.',
          details:
              'userId=${updated.id} username=${updated.username} remember=$remember',
          userId: updated.id,
          storeId: appIdentity.storeId,
          branchId: appIdentity.branchId,
          sessionId: _deviceId,
          traceId: _deviceId,
          devicePlatform: appIdentity.platform.name,
          deviceModel: appIdentity.deviceName.isNotEmpty
              ? appIdentity.deviceName
              : _deviceId,
          isImportant: true,
        ),
      );
      unawaited(AuditLogger.record(
        entityType: 'authentication',
        entityId: updated.id,
        action: 'login_success',
        summary: 'User logged in',
        details: 'remember=$remember',
        userId: updated.id,
        userName: updated.username,
        storeId: appIdentity.storeId,
        branchId: appIdentity.branchId,
        sessionId: _deviceId,
        traceId: _deviceId,
        deviceId: _deviceId,
        sourceModule: 'security',
        isImportant: true,
      ));
      return true;
    }
    unawaited(
      AppLogger.warning(
        area: 'login',
        action: 'login_failed',
        message: 'User not found or inactive.',
        details: 'username=$normalized',
        storeId: appIdentity.storeId,
        branchId: appIdentity.branchId,
        devicePlatform: appIdentity.platform.name,
        deviceModel: appIdentity.deviceName.isNotEmpty
            ? appIdentity.deviceName
            : _deviceId,
        isImportant: true,
      ),
    );
    _registerLoginFailure(normalized, reason: 'unknown_or_inactive_user');
    return false;
  }

  Future<void> logout() async {
    final user = _activeUser;
    final authCache = AccountAuthCache.load();
    if (authCache != null) {
      if (authCache.accountToken.trim().isNotEmpty ||
          authCache.refreshToken.trim().isNotEmpty) {
        try {
          await AccountAuthService().logout(
            accountToken: authCache.accountToken,
            refreshToken: authCache.refreshToken,
          );
        } catch (error) {
          // Report the remote best-effort failure without exposing credential
          // material or preventing the local atomic logout from completing.
          try {
            await AppLogger.warning(
              area: 'login',
              action: 'remote_logout_failed_local_continued',
              message:
                  'Remote sign-out failed; local logout continued.',
              details: 'errorType=${error.runtimeType}',
              storeId: appIdentity.storeId,
              branchId: appIdentity.branchId,
              devicePlatform: appIdentity.platform.name,
              deviceModel: appIdentity.deviceName.isNotEmpty
                  ? appIdentity.deviceName
                  : _deviceId,
              isImportant: true,
            );
          } catch (_) {
            // The diagnostic sink is also best-effort; local logout proceeds.
          }
        }
      }
    }
    final activeMarkerBefore =
        LocalDatabaseService.getString(AppStore._activeUserKey) ?? '';
    final rememberMarkerBefore = LocalDatabaseService.getString(
          AppStore._rememberLoginKey,
        ) ??
        (_rememberLogin ? 'true' : 'false');
    await LocalDatabaseService.setScalarStringsAtomically(<String, String>{
      AppStore._activeUserKey: '',
      AppStore._rememberLoginKey: 'false',
    });
    if (authCache != null) {
      try {
        await AccountAuthCache.clearStrict();
      } catch (error, stackTrace) {
        await LocalDatabaseService.setScalarStringsAtomically(<String, String>{
          AppStore._activeUserKey: activeMarkerBefore,
          AppStore._rememberLoginKey: rememberMarkerBefore,
        });
        Error.throwWithStackTrace(error, stackTrace);
      }
    }
    // Publish the local session only after both durable logout markers commit.
    _clearSensitiveActionAuthorization();
    _activeUser = null;
    _rememberLogin = false;
    unawaited(
      AppLogger.info(
        area: 'login',
        action: 'logout',
        message: 'User logged out.',
        details:
            user == null ? '' : 'userId=${user.id} username=${user.username}',
        userId: user?.id ?? '',
        storeId: appIdentity.storeId,
        branchId: appIdentity.branchId,
        devicePlatform: appIdentity.platform.name,
        deviceModel: appIdentity.deviceName.isNotEmpty
            ? appIdentity.deviceName
            : _deviceId,
        isImportant: true,
      ),
    );
    unawaited(AuditLogger.record(
      entityType: 'authentication',
      entityId: user?.id ?? '',
      action: 'logout',
      summary: 'User logged out',
      userId: user?.id ?? '',
      userName: user?.username ?? '',
      storeId: appIdentity.storeId,
      branchId: appIdentity.branchId,
      sessionId: _deviceId,
      traceId: _deviceId,
      deviceId: _deviceId,
      sourceModule: 'security',
      isImportant: true,
    ));
    notifyListeners();
  }

  Future<void> applySessionUser({
    required AppUser activeUser,
    required String currentRole,
    required Set<String> permissions,
    required bool rememberLogin,
  }) async {
    final index = _users.indexWhere((item) => item.id == activeUser.id);
    if (index == -1) {
      _users.add(activeUser);
    } else {
      _users[index] = activeUser;
    }
    _activeUser = activeUser;
    _currentRole = currentRole;
    _rememberLogin = rememberLogin;
    await LocalDatabaseService.setString(
        AppStore._activeUserKey, activeUser.id);
    await LocalDatabaseService.setString(AppStore._currentRoleKey, currentRole);
    await LocalDatabaseService.setString(
      AppStore._rememberLoginKey,
      rememberLogin ? 'true' : 'false',
    );
    await _saveRolesAndUsers();
    notifyListeners();
  }

  Future<void> clearSessionUser() async {
    _clearSensitiveActionAuthorization();
    _activeUser = null;
    _rememberLogin = false;
    await LocalDatabaseService.setString(AppStore._activeUserKey, '');
    await LocalDatabaseService.setString(AppStore._currentRoleKey, 'admin');
    await LocalDatabaseService.setString(AppStore._rememberLoginKey, 'false');
    notifyListeners();
  }

  Future<void> _loadSessionPermissionsFromStorage() async {
    _currentRole =
        LocalDatabaseService.getString(AppStore._currentRoleKey) ?? 'admin';
  }

  Future<void> _restoreActiveUserFromStorage() async {
    final activeId = LocalDatabaseService.getString(AppStore._activeUserKey);
    if (activeId == null || activeId.trim().isEmpty) return;
    final match =
        _users.where((user) => user.id == activeId).toList(growable: false);
    if (match.isEmpty) return;
    _activeUser = match.first;
  }

  Future<void> _refreshAuthFlags() async {
    _rememberLogin =
        LocalDatabaseService.getString(AppStore._rememberLoginKey) == 'true';
  }

  void refreshUi() {
    notifyListeners();
  }

  Future<bool> applySupportPasswordResetToLocalUser({
    required String username,
    required String newPassword,
  }) => _serializeSyncMaintenance(() async {
    final normalized = username.trim().toLowerCase();
    final cleanPassword = newPassword.trim();
    if (normalized.isEmpty || cleanPassword.length < 6) return false;
    final index = _users.indexWhere(
      (user) => user.isActive && user.username.trim().toLowerCase() == normalized,
    );
    if (index < 0) return false;
    final current = _users[index];
    if (await _verifyPasswordAsync(cleanPassword, current.passwordHash)) {
      return true;
    }

    final next = current.copyWith(
      passwordHash: await _hashPasswordAsync(cleanPassword),
      updatedAt: DateTime.now(),
    );
    try {
      await LocalDatabaseService.runSqliteAuthoritativeTransaction(() async {
        _users[index] = next;
        await _saveRolesAndUsers();
      });
    } catch (_) {
      _users[index] = current;
      await LocalDatabaseService.refreshSqliteMirrorAfterRollback();
      rethrow;
    }
    notifyListeners();
    return true;
  });

  Future<bool> verifyAdminPassword(String password) async {
    final user = _activeUser;
    if (user == null || !_isAdmin) return false;
    return _verifyPasswordAsync(password, user.passwordHash);
  }

  Future<bool> _verifyPasswordAsync(String password, String storedHash) async {
    if (storedHash.startsWith(AppStore._passwordHashPrefix)) {
      return compute(_verifyPasswordInBackground, <String, String>{
        'password': password.trim(),
        'storedHash': storedHash,
      });
    }
    return _verifyPassword(password, storedHash);
  }

  bool _verifyPassword(String password, String storedHash) {
    final cleaned = password.trim();
    if (storedHash.startsWith(AppStore._passwordHashPrefix)) {
      final parts = storedHash.split(':');
      if (parts.length != 4) return false;
      final iterations = int.tryParse(parts[1]);
      if (iterations == null || iterations < 100000) return false;
      return storedHash ==
          _hashPasswordWithSalt(cleaned, parts[2], iterations: iterations);
    }

    // Backward compatibility for accounts created before the password hash
    // upgrade. Password changes and first-run setup now write PBKDF2 hashes.
    if (storedHash.startsWith(AppStore._legacyLocalCredentialHashPrefix)) {
      final parts = storedHash.split(':');
      if (parts.length != 3) return false;
      return storedHash ==
          _hashLegacyLocalCredentialWithSalt(cleaned, parts[1]);
    }
    return false;
  }

  Future<void> addOrUpdateRole(
      UserRole role, {String? createRequestId, String? updateRequestId}) async {
    if (role.id.trim().isEmpty && createRequestId != null &&
        LocalDatabaseService.isSqliteAuthoritative &&
        SqliteMigrationManager.database != null) {
      await _createRoleWithRequest(role, createRequestId);
      return;
    }
    if (role.id.trim().isNotEmpty && updateRequestId != null &&
        LocalDatabaseService.isSqliteAuthoritative &&
        SqliteMigrationManager.database != null) {
      await _updateRoleWithRequest(role, updateRequestId);
      return;
    }
    if (LocalDatabaseService.isSqliteAuthoritative &&
        SqliteMigrationManager.database != null) {
      await _addOrUpdateRoleWithoutRequest(role);
      return;
    }
    requirePermission(AppPermission.rolesManage);
    _requireSensitiveActionAuthorization(SensitiveAction.rolesManage);
    if (role.name.trim().isEmpty) throw ArgumentError('Role name is required.');
    if (role.id == 'admin') {
      throw StateError('The built-in Admin role cannot be edited.');
    }
    final now = DateTime.now();
    final id =
        role.id.trim().isEmpty ? 'role_${now.microsecondsSinceEpoch}' : role.id;
    final saved = UserRole(
      id: id,
      name: role.name.trim(),
      permissions: role.permissions.intersection(
        Set<String>.from(AppPermission.all),
      ),
      isSystem: false,
      createdAt: role.createdAt ?? now,
      updatedAt: now,
    );
    final index = _roles.indexWhere((item) => item.id == id);
    if (index == -1) {
      _roles.add(saved);
    } else {
      if (_roles[index].isSystem) {
        throw StateError('System roles cannot be edited.');
      }
      _roles[index] = saved;
    }
    _recordSyncChange(
      entityType: 'role',
      entityId: saved.id,
      operation: index == -1 ? 'create' : 'update',
      payload: saved.toJson(),
    );
    await _saveRolesAndUsers();
    await _saveSyncStateOnly();
    await AuditLogger.record(
      entityType: 'role',
      entityId: saved.id,
      action: index == -1 ? 'create' : 'update',
      summary: index == -1 ? 'Role created' : 'Role updated',
      details: jsonEncode(<String, Object?>{
        'name': saved.name,
        'permissions': saved.permissions.toList()..sort(),
      }),
      userId: _activeUser?.id ?? '',
      userName: _activeUser?.username ?? '',
      storeId: appIdentity.storeId,
      branchId: appIdentity.branchId,
      sessionId: _deviceId,
      traceId: _deviceId,
      deviceId: _deviceId,
      sourceModule: 'security',
      isImportant: true,
    );
    notifyListeners();
  }

  Future<void> _addOrUpdateRoleWithoutRequest(UserRole role) =>
      _serializeSyncMaintenance(() async {
    requirePermission(AppPermission.rolesManage);
    _requireSensitiveActionAuthorization(SensitiveAction.rolesManage);
    if (role.name.trim().isEmpty) throw ArgumentError('Role name is required.');
    final db = SqliteMigrationManager.database!;
    final requestedId = role.id.trim();
    final id = requestedId.isEmpty
        ? 'role_${DateTime.now().microsecondsSinceEpoch}'
        : requestedId;
    if (id == 'admin') {
      throw StateError('The built-in Admin role cannot be edited.');
    }
    UserRole? saved;
    List<UserRole>? updatedRoles;
    var isCreate = false;
    await _persistBusinessAndSync(
      db,
      entityType: 'role',
      entityId: id,
      operation: 'update',
      resolveOperation: () => isCreate ? 'create' : 'update',
      payload: const {},
      preparePayload: () async {
        final durableRoles = await BusinessSqliteStore.readRoles(db);
        final index = durableRoles.indexWhere((item) => item.id == id);
        final current = index == -1 ? null : durableRoles[index];
        isCreate = current == null;
        if (current?.isSystem == true || role.isSystem) {
          throw StateError('System roles cannot be edited.');
        }
        final now = DateTime.now();
        saved = UserRole(
          id: id,
          name: role.name.trim(),
          permissions: role.permissions.intersection(
              Set<String>.from(AppPermission.all)),
          isSystem: false,
          createdAt: current?.createdAt ?? role.createdAt ?? now,
          updatedAt: now,
        );
        updatedRoles = List<UserRole>.from(durableRoles);
        if (isCreate) {
          updatedRoles!.add(saved!);
        } else {
          updatedRoles![index] = saved!;
        }
        return saved!.toJson();
      },
      writeBusiness: () async {
        await BusinessSqliteStore.saveKeyJson(
          db,
          AppStore._rolesKey,
          jsonEncode(updatedRoles!.map((item) => item.toJson()).toList()),
        );
        final row = saved!;
        await AuditLogger.record(
          entityType: 'role', entityId: row.id,
          action: isCreate ? 'create' : 'update',
          summary: isCreate ? 'Role created' : 'Role updated',
          details: jsonEncode(<String, Object?>{
            'name': row.name,
            'permissions': row.permissions.toList()..sort(),
          }),
          userId: _activeUser?.id ?? '', userName: _activeUser?.username ?? '',
          storeId: appIdentity.storeId, branchId: appIdentity.branchId,
          sessionId: _deviceId, traceId: _deviceId, deviceId: _deviceId,
          sourceModule: 'security', isImportant: true,
          transactionDatabase: db,
        );
      },
    );
    final row = saved!;
    final index = _roles.indexWhere((item) => item.id == row.id);
    if (index == -1) {
      _roles.add(row);
    } else {
      _roles[index] = row;
    }
    notifyListeners();
  });

  Future<void> _updateRoleWithRequest(UserRole role, String requestId) =>
      _serializeSyncMaintenance(() async {
    requirePermission(AppPermission.rolesManage);
    _requireSensitiveActionAuthorization(SensitiveAction.rolesManage);
    if (role.id.trim().isEmpty || role.name.trim().isEmpty) {
      throw ArgumentError('An existing role and name are required.');
    }
    if (role.id == 'admin') {
      throw StateError('The built-in Admin role cannot be edited.');
    }
    final db = SqliteMigrationManager.database!;
    final key = _createIntentKey('role_update', requestId)!;
    final permissions = role.permissions.intersection(
      Set<String>.from(AppPermission.all),
    );
    final fingerprint = _createIntentFingerprint([
      role.id.trim(), role.name.trim(), permissions.toList()..sort(),
    ]);
    UserRole? saved;
    List<UserRole>? updatedRoles;
    await _persistBusinessAndSync(
      db,
      entityType: 'role',
      entityId: role.id.trim(),
      operation: 'update',
      payload: const {},
      preparePayload: () async {
        final raw = await BusinessSqliteStore.readEntityListJsonByKey(
            db, AppStore._rolesKey);
        final durableRoles = (jsonDecode(raw ?? '[]') as List)
            .map((item) => UserRole.fromJson(
                Map<String, dynamic>.from(item as Map)))
            .toList();
        final index = durableRoles.indexWhere((item) => item.id == role.id);
        if (index == -1) throw StateError('Role no longer exists.');
        if (await _isCommittedCreateIntent(db, key, fingerprint)) {
          saved = durableRoles[index];
          return null;
        }
        if (durableRoles[index].isSystem) {
          throw StateError('System roles cannot be edited.');
        }
        final now = DateTime.now();
        saved = UserRole(
          id: durableRoles[index].id,
          name: role.name.trim(),
          permissions: permissions,
          isSystem: false,
          createdAt: durableRoles[index].createdAt,
          updatedAt: now,
        );
        updatedRoles = List<UserRole>.from(durableRoles)..[index] = saved!;
        return saved!.toJson();
      },
      writeBusiness: () async {
        await BusinessSqliteStore.saveKeyJson(
          db,
          AppStore._rolesKey,
          jsonEncode(updatedRoles!.map((item) => item.toJson()).toList()),
        );
        await AuditLogger.record(
          entityType: 'role', entityId: role.id, action: 'update',
          summary: 'Role updated',
          details: jsonEncode(<String, Object?>{
            'name': saved!.name,
            'permissions': saved!.permissions.toList()..sort(),
          }),
          userId: _activeUser?.id ?? '', userName: _activeUser?.username ?? '',
          storeId: appIdentity.storeId, branchId: appIdentity.branchId,
          sessionId: _deviceId, traceId: _deviceId, deviceId: _deviceId,
          sourceModule: 'security', isImportant: true,
          transactionDatabase: db,
        );
        await _saveCreateIntent(db, key, fingerprint);
      },
    );
    final row = saved!;
    final index = _roles.indexWhere((item) => item.id == row.id);
    if (index == -1) {
      _roles.add(row);
    } else {
      _roles[index] = row;
    }
    notifyListeners();
  });

  Future<void> _createRoleWithRequest(UserRole role, String requestId) =>
      _serializeSyncMaintenance(() async {
    requirePermission(AppPermission.rolesManage);
    _requireSensitiveActionAuthorization(SensitiveAction.rolesManage);
    if (role.name.trim().isEmpty) throw ArgumentError('Role name is required.');
    if (role.id.trim().isNotEmpty) {
      throw ArgumentError('A create request must not contain a role ID.');
    }
    final db = SqliteMigrationManager.database!;
    final key = _createIntentKey('role', requestId)!;
    final permissions = role.permissions.intersection(
      Set<String>.from(AppPermission.all),
    );
    final fingerprint = _createIntentFingerprint([
      role.name.trim(), permissions.toList()..sort(),
    ]);
    final id = 'role_${key.substring('create_intent_v1_'.length)}';
    UserRole? saved;
    await _persistBusinessAndSync(
      db,
      entityType: 'role',
      entityId: id,
      operation: 'create',
      payload: const {},
      preparePayload: () async {
        final raw = await BusinessSqliteStore.readEntityListJsonByKey(
            db, AppStore._rolesKey);
        final durableRoles = (jsonDecode(raw ?? '[]') as List)
            .map((item) => UserRole.fromJson(
                Map<String, dynamic>.from(item as Map)))
            .toList();
        final existing = durableRoles.where((item) => item.id == id).firstOrNull;
        if (await _isCommittedCreateIntent(db, key, fingerprint)) {
          if (existing == null) {
            throw StateError('Created role is missing after committed request.');
          }
          saved = existing;
          return null;
        }
        if (existing != null) throw StateError('Role ID already exists.');
        final now = DateTime.now();
        saved = UserRole(
          id: id, name: role.name.trim(), permissions: permissions,
          isSystem: false, createdAt: now, updatedAt: now,
        );
        return saved!.toJson();
      },
      writeBusiness: () async {
        final roleList = (jsonDecode(
                await BusinessSqliteStore.readEntityListJsonByKey(
                    db, AppStore._rolesKey) ?? '[]') as List)
            .map((item) => UserRole.fromJson(
                Map<String, dynamic>.from(item as Map)))
            .toList();
        roleList.add(saved!);
        await BusinessSqliteStore.saveKeyJson(
          db, AppStore._rolesKey,
          jsonEncode(roleList.map((item) => item.toJson()).toList()),
        );
        await AuditLogger.record(
          entityType: 'role', entityId: id, action: 'create',
          summary: 'Role created',
          details: jsonEncode(<String, Object?>{
            'name': saved!.name,
            'permissions': saved!.permissions.toList()..sort(),
          }),
          userId: _activeUser?.id ?? '', userName: _activeUser?.username ?? '',
          storeId: appIdentity.storeId, branchId: appIdentity.branchId,
          sessionId: _deviceId, traceId: _deviceId, deviceId: _deviceId,
          sourceModule: 'security', isImportant: true,
          transactionDatabase: db,
        );
        await _saveCreateIntent(db, key, fingerprint);
      },
    );
    final row = saved!;
    final index = _roles.indexWhere((item) => item.id == row.id);
    if (index == -1) {
      _roles.add(row);
    } else {
      _roles[index] = row;
    }
    notifyListeners();
  });

  Future<void> deleteRole(String id) async {
    if (LocalDatabaseService.isSqliteAuthoritative &&
        SqliteMigrationManager.database != null) {
      await _deleteRoleWithTransaction(id);
      return;
    }
    requirePermission(AppPermission.rolesManage);
    _requireSensitiveActionAuthorization(SensitiveAction.rolesManage);
    if (id == 'admin') throw StateError('The Admin role cannot be deleted.');
    if (_users.any((user) => user.roleId == id)) {
      throw StateError('Move users to another role before deleting this role.');
    }
    final removed = _roles.firstWhere(
      (role) => role.id == id && !role.isSystem,
    );
    _roles.removeWhere((role) => role.id == id && !role.isSystem);
    _recordSyncChange(
      entityType: 'role',
      entityId: id,
      operation: 'delete',
      payload: removed.toJson(),
    );
    await _saveRolesAndUsers();
    await _saveSyncStateOnly();
    await AuditLogger.record(
      entityType: 'role',
      entityId: id,
      action: 'delete',
      summary: 'Role deleted',
      details: jsonEncode(<String, Object?>{
        'name': removed.name,
        'permissions': removed.permissions.toList()..sort(),
      }),
      userId: _activeUser?.id ?? '',
      userName: _activeUser?.username ?? '',
      storeId: appIdentity.storeId,
      branchId: appIdentity.branchId,
      sessionId: _deviceId,
      traceId: _deviceId,
      deviceId: _deviceId,
      sourceModule: 'security',
      isImportant: true,
    );
    notifyListeners();
  }

  Future<void> _deleteRoleWithTransaction(String id) =>
      _serializeSyncMaintenance(() async {
    requirePermission(AppPermission.rolesManage);
    _requireSensitiveActionAuthorization(SensitiveAction.rolesManage);
    if (id == 'admin') throw StateError('The Admin role cannot be deleted.');
    final db = SqliteMigrationManager.database!;
    UserRole? removed;
    List<UserRole>? remaining;
    await _persistBusinessAndSync(
      db,
      entityType: 'role',
      entityId: id,
      operation: 'delete',
      payload: const {},
      preparePayload: () async {
        final raw = await BusinessSqliteStore.readEntityListJsonByKey(
            db, AppStore._rolesKey);
        final durableRoles = (jsonDecode(raw ?? '[]') as List)
            .map((item) => UserRole.fromJson(
                Map<String, dynamic>.from(item as Map)))
            .toList();
        final target = durableRoles.where((role) => role.id == id).firstOrNull;
        if (target == null || target.isSystem) {
          throw StateError('Role not found or protected.');
        }
        final durableUsers = await BusinessSqliteStore.readUsers(db);
        if (durableUsers.any((user) => user.roleId == id)) {
          throw StateError('Move users to another role before deleting this role.');
        }
        removed = target;
        remaining = durableRoles.where((role) => role.id != id).toList();
        return target.toJson();
      },
      writeBusiness: () async {
        await BusinessSqliteStore.saveKeyJson(
          db,
          AppStore._rolesKey,
          jsonEncode(remaining!.map((role) => role.toJson()).toList()),
        );
        await AuditLogger.record(
          entityType: 'role', entityId: id, action: 'delete',
          summary: 'Role deleted',
          details: jsonEncode(<String, Object?>{
            'name': removed!.name,
            'permissions': removed!.permissions.toList()..sort(),
          }),
          userId: _activeUser?.id ?? '', userName: _activeUser?.username ?? '',
          storeId: appIdentity.storeId, branchId: appIdentity.branchId,
          sessionId: _deviceId, traceId: _deviceId, deviceId: _deviceId,
          sourceModule: 'security', isImportant: true,
          transactionDatabase: db,
        );
      },
    );
    _roles.removeWhere((role) => role.id == id);
    notifyListeners();
  });

  bool _isStoreOwnerUser(AppUser user) {
    return user.isSystem && user.roleId == 'admin';
  }

  Future<void> _syncStoreOwnerUserToControlPlane(
    AppUser current,
    AppUser desired, {
    String? password,
  }) async {
    var cache = AccountAuthCache.load();
    var token = cache?.accountToken.trim() ?? '';
    final localStoreId = appIdentity.storeId.trim();
    final onlineStoreId = cache?.storeId.trim() ?? '';
    if (cache == null ||
        cache.accountType != 'store_owner' ||
        localStoreId.isEmpty ||
        onlineStoreId.isEmpty ||
        localStoreId != onlineStoreId ||
        token.isEmpty) {
      throw const AppStoreActionException(
        'The Store Owner must be signed in to the matching store account before editing this password.',
      );
    }

    final authService = AccountAuthService();
    final session = await authService.refreshSession(
      accountToken: token,
      refreshToken: cache.refreshToken,
    );
    if (session.ok) {
      if (session.accountType != 'store_owner' ||
          session.storeId.trim() != localStoreId) {
        throw const AppStoreActionException(
          'The signed-in account does not belong to this Store Owner.',
        );
      }
      cache = AccountAuthCache.load() ?? cache;
      final previous = cache;
      await AccountAuthCache.save(
        previous.copyWith(
          accountId: session.accountId.isNotEmpty
              ? session.accountId
              : previous.accountId,
          storeId:
              session.storeId.isNotEmpty ? session.storeId : previous.storeId,
          branchId: session.branchId.isNotEmpty
              ? session.branchId
              : previous.branchId,
          subscriptionStatus: session.subscriptionStatus.isNotEmpty
              ? session.subscriptionStatus
              : previous.subscriptionStatus,
          username: session.username.isNotEmpty
              ? session.username
              : previous.username,
          storeSlug: session.storeSlug.isNotEmpty
              ? session.storeSlug
              : previous.storeSlug,
          storeName: session.storeName.isNotEmpty
              ? session.storeName
              : previous.storeName,
          loginName: session.loginName.isNotEmpty
              ? session.loginName
              : previous.loginName,
          accountType: session.accountType.isNotEmpty
              ? session.accountType
              : previous.accountType,
          trialEndsAt: session.trialEndsAt ?? previous.trialEndsAt,
          devicesLimit: session.devicesLimit ?? previous.devicesLimit,
          adminToken: session.adminToken.isNotEmpty
              ? session.adminToken
              : previous.adminToken,
          accountToken: session.accountToken.isNotEmpty
              ? session.accountToken
              : previous.accountToken,
          refreshToken: session.refreshToken.isNotEmpty
              ? session.refreshToken
              : previous.refreshToken,
          directSyncEnabled: session.directSyncEnabled,
          lastVerifiedAt: DateTime.now(),
        ),
      );
      token = session.accountToken.isNotEmpty ? session.accountToken : token;
    } else if (session.message.toLowerCase().contains('session') ||
        session.message.toLowerCase().contains('unauthorized') ||
        session.message.toLowerCase().contains('token') ||
        session.message.contains('401')) {
      throw const AppStoreActionException(
        'Account re-authentication required before editing the protected Store Owner.',
      );
    }

    final normalizedUsername = desired.username.trim().toLowerCase();
    final cleanName = desired.fullName.trim().isEmpty
        ? 'Administrator'
        : desired.fullName.trim();
    final result = await authService.updateOwnerProfile(
      accountToken: token,
      username: normalizedUsername,
      fullName: cleanName,
      newPassword: password,
    );
    if (!result.ok) {
      final msg = result.message.toLowerCase();
      if (msg.contains('session') ||
          msg.contains('unauthorized') ||
          msg.contains('token') ||
          msg.contains('401')) {
        throw const AppStoreActionException(
          'Account re-authentication required before editing the protected Store Owner.',
        );
      }
      throw AppStoreActionException(
        result.message.isEmpty
            ? 'The account service rejected the Store Owner update. Local changes were not saved.'
            : result.message,
      );
    }
    cache = AccountAuthCache.load();
    if (cache != null) {
      await AccountAuthCache.save(
        cache.copyWith(
          accountId:
              result.accountId.isNotEmpty ? result.accountId : cache.accountId,
          storeId: result.storeId.isNotEmpty ? result.storeId : cache.storeId,
          branchId:
              result.branchId.isNotEmpty ? result.branchId : cache.branchId,
          subscriptionStatus: result.subscriptionStatus.isNotEmpty
              ? result.subscriptionStatus
              : cache.subscriptionStatus,
          username:
              result.username.isNotEmpty ? result.username : normalizedUsername,
          storeSlug:
              result.storeSlug.isNotEmpty ? result.storeSlug : cache.storeSlug,
          storeName:
              result.storeName.isNotEmpty ? result.storeName : cache.storeName,
          loginName:
              result.loginName.isNotEmpty ? result.loginName : cache.loginName,
          accountType: result.accountType.isNotEmpty
              ? result.accountType
              : cache.accountType,
          trialEndsAt: result.trialEndsAt ?? cache.trialEndsAt,
          devicesLimit: result.devicesLimit ?? cache.devicesLimit,
          adminToken: result.adminToken.isNotEmpty
              ? result.adminToken
              : cache.adminToken,
          accountToken: result.accountToken.isNotEmpty
              ? result.accountToken
              : cache.accountToken,
          directSyncEnabled: result.directSyncEnabled,
          lastVerifiedAt: DateTime.now(),
        ),
      );
    }
  }

  AppUser? get storeOwnerUser {
    for (final user in _users) {
      if (_isStoreOwnerUser(user)) return user;
    }
    return null;
  }
}
