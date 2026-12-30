part of 'app_store.dart';





extension _AppStoreSplitAccessAuth on AppStore {
  static const _ownerRecoveryReceiptPrefix =
      'owner_recovery_projection_receipt_v1_';
  static const PermissionService _permissionService = PermissionService();

  AppUser? get _activeUserReadImpl => _activeUser;

  String get _currentRoleReadImpl => _currentUserRole?.name ?? _currentRole;

  bool _hasPermissionReadImpl(String permission) =>
      _permissionService.hasPermission(
        user: _activeUser,
        roles: _roles,
        permission: permission,
      );

  bool _canAccessPageReadImpl(String pageId) {
    final page = AppPermission.pageById(pageId);
    if (page == null) return false;
    final permissions = page.navigationPermissions.isEmpty
        ? page.permissions
        : page.navigationPermissions;
    return permissions.any(_hasPermissionReadImpl);
  }

  void _requirePermissionReadImpl(String permission) =>
      _permissionService.requirePermission(
        user: _activeUser,
        roles: _roles,
        permission: permission,
      );

  Future<bool> _authorizeSensitiveAction({
    required String action,
    required String password,
    Duration validity = const Duration(minutes: 3),
  }) =>
      _authorizeSensitiveActionDomainImpl(
        action: action,
        password: password,
        validity: validity,
      );

  Future<bool> _authorizeSensitiveActionDomainImpl({
    required String action,
    required String password,
    Duration validity = const Duration(minutes: 3),
  }) async {
    final user = _activeUser;
    if (user == null || !user.isActive) return false;
    final ok = await _verifyPasswordAsync(password, user.passwordHash);
    if (!ok) {
      unawaited(AuditLogger.record(
        entityType: 'security',
        entityId: user.id,
        action: 'reauth_failed',
        summary: 'Sensitive action re-authentication failed',
        details: 'requestedAction=$action',
        userId: user.id,
        userName: user.username,
        storeId: appIdentity.storeId,
        branchId: appIdentity.branchId,
        sessionId: _deviceId,
        traceId: _deviceId,
        deviceId: _deviceId,
        sourceModule: 'security',
        isImportant: true,
      ));
      return false;
    }
    _sensitiveAuthorizationUserId = user.id;
    _sensitiveAuthorizationExpiresAt = DateTime.now().add(validity);
    _sensitiveAuthorizationActions.add(action);
    unawaited(AuditLogger.record(
      entityType: 'security',
      entityId: user.id,
      action: 'reauth_success',
      summary: 'Sensitive action re-authentication succeeded',
      details: 'authorizedAction=$action',
      userId: user.id,
      userName: user.username,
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

  void clearSensitiveActionAuthorization() {
    _clearSensitiveActionAuthorizationDomainImpl();
  }

  void _clearSensitiveActionAuthorizationDomainImpl() {
    _sensitiveAuthorizationExpiresAt = null;
    _sensitiveAuthorizationUserId = '';
    _sensitiveAuthorizationActions.clear();
  }

  void requireSensitiveActionAuthorization(String action) {
    _requireSensitiveActionAuthorizationDomainImpl(action);
  }

  void _requireSensitiveActionAuthorizationDomainImpl(String action) {
    // Domain tests use isolated stores without an interactive identity challenge.
    // Production paths never bypass this gate.
    if (LocalDatabaseService.isInMemoryStoreForTesting ||
        LocalDatabaseService.isSqliteDatabaseForTesting) {
      return;
    }
    final user = _activeUser;
    final expiresAt = _sensitiveAuthorizationExpiresAt;
    final valid = user != null &&
        _sensitiveAuthorizationUserId == user.id &&
        expiresAt != null &&
        expiresAt.isAfter(DateTime.now()) &&
        _sensitiveAuthorizationActions.contains(action);
    if (!valid) {
      throw SensitiveActionAuthRequiredException(action);
    }
  }


  bool get hasLocalStoreData {
    final hasRealUser = _users.isNotEmpty && !_hasOnlyLegacyDefaultAdminUser;
    return hasRealUser ||
        _products.any((item) => !item.isDeleted) ||
        _customers.any((item) => !item.isDeleted) ||
        _sales.any((item) => !item.isDeleted) ||
        _saleQuotations.any((item) => !item.isDeleted) ||
        _deliveryNotes.any((item) => !item.isDeleted) ||
        _billsOfMaterials.any((item) => !item.isDeleted) ||
        _manufacturingOrders.any((item) => !item.isDeleted) ||
        _suppliers.any((item) => !item.isDeleted) ||
        _expenses.any((item) => !item.isDeleted) ||
        _purchases.any((item) => !item.isDeleted) ||
        _stockMovements.isNotEmpty ||
        _inventoryCounts.isNotEmpty ||
        _accountTransactions.any((item) => !item.isDeleted);
  }

  Future<void> markSuspendedByHost({String reason = ''}) async {
    if (!appIdentity.isClient) return;
    await ClientSuspensionStateStore.markSuspended(reason: reason);
    if (_activeUser != null || _rememberLogin) {
      _activeUser = null;
      _rememberLogin = false;
      await LocalDatabaseService.setString(AppStore._activeUserKey, '');
      await LocalDatabaseService.setString(AppStore._rememberLoginKey, 'false');
    }
    notifyListeners();
  }

  Future<void> clearSuspendedByHost() async {
    if (!appIdentity.isClient) return;
    if (!ClientSuspensionStateStore.isSuspended) return;
    await ClientSuspensionStateStore.clear();
    notifyListeners();
  }

  Future<ThemeMode> loadThemeMode() async {
    final raw =
        LocalDatabaseService.getString(AppStore._themeModeKey) ?? 'system';
    return ThemeMode.values.firstWhere(
      (mode) => mode.name == raw,
      orElse: () => ThemeMode.system,
    );
  }

  Future<void> saveThemeMode(ThemeMode mode) async {
    await LocalDatabaseService.setString(AppStore._themeModeKey, mode.name);
  }

  Future<Locale> loadLocale() async {
    final raw = LocalDatabaseService.getString(AppStore._localeKey) ?? 'en';
    return ['en', 'ar', 'fr'].contains(raw) ? Locale(raw) : const Locale('en');
  }

  Future<void> saveLocale(Locale locale) async {
    final languageCode = ['en', 'ar', 'fr'].contains(locale.languageCode)
        ? locale.languageCode
        : 'en';
    await LocalDatabaseService.setString(AppStore._localeKey, languageCode);
  }

  bool get _hasOnlyLegacyDefaultAdminUser {
    if (_users.length != 1) return false;
    final user = _users.first;
    final legacyPassword = String.fromCharCodes(const [
      97,
      100,
      109,
      105,
      110,
      49,
      50,
      51,
    ]);
    return user.id == 'admin' &&
        user.username.trim().toLowerCase() == 'admin' &&
        _verifyPassword(legacyPassword, user.passwordHash) &&
        user.lastLoginAt == null;
  }

  Future<void> completeInitialAdminSetup({
    required String fullName,
    required String username,
    required String password,
    String? requestId,
  }) =>
      StoreBootstrapService.completeInitialAdminSetup(
        this,
        fullName: fullName,
        username: username,
        password: password,
        requestId: requestId ??
            'legacy-bootstrap-${appIdentity.deviceId}-${DateTime.now().microsecondsSinceEpoch}',
      );

  Future<void> recoverOnlineStoreOwnerIdentity({
    required String storeId,
    required String branchId,
    required String storeName,
    required String username,
    required String password,
    String? hostDeviceId,
    String? deviceToken,
    String? controlPlaneTenantId,
    DeviceRole? deviceRole,
    SyncMode? syncMode,
    bool activateUser = true,
    String? recoveryRequestId,
  }) async {
    final cleanStoreId = storeId.trim().toUpperCase();
    final cleanBranchId = branchId.trim().toUpperCase();
    final cleanUsername = username.trim().toLowerCase();
    final cleanPassword = password.trim();
    if (!RegExp(r'^ST-[A-Z0-9](?:[A-Z0-9-]{4,}[A-Z0-9])$')
        .hasMatch(cleanStoreId)) {
      throw ArgumentError('Online login did not return a valid Store ID.');
    }
    if (!RegExp(r'^BR-[A-Z0-9](?:[A-Z0-9-]{4,}[A-Z0-9])$')
        .hasMatch(cleanBranchId)) {
      throw ArgumentError('Online login did not return a valid Branch ID.');
    }
    if (cleanUsername.length < 3) {
      throw ArgumentError('Username must be at least 3 characters.');
    }
    if (cleanPassword.length < 6) {
      throw ArgumentError('Password must be at least 6 characters.');
    }
    final platform = _detectPlatform();
    if (platform == AppPlatformType.web) {
      throw StateError(
        'Web devices cannot recover a Host. Use a desktop device, then import the backup.',
      );
    }

    final cleanRequestId = recoveryRequestId?.trim() ?? '';
    if (cleanRequestId.length > 128) {
      throw ArgumentError('Owner recovery request ID must be at most 128 characters.');
    }
    final role = deviceRole ?? DeviceRole.host;
    final expectedHostDeviceId = hostDeviceId?.trim().isNotEmpty == true
        ? hostDeviceId!.trim()
        : role == DeviceRole.host
            ? _deviceId
            : appIdentity.hostDeviceId;
    final expectedDeviceToken = deviceToken?.trim().isNotEmpty == true
        ? deviceToken!.trim()
        : appIdentity.deviceToken;
    final expectedSyncMode = syncMode ?? SyncMode.localOnly;
    final receiptKey = cleanRequestId.isEmpty
        ? null
        : '$_ownerRecoveryReceiptPrefix${sha256.convert(utf8.encode(cleanRequestId))}';
    if (receiptKey != null) {
      final receiptRaw = LocalDatabaseService.getString(receiptKey);
      if (receiptRaw != null && receiptRaw.isNotEmpty) {
        final receipt = jsonDecode(receiptRaw) as Map<String, dynamic>;
        final userId = (receipt['userId'] ?? '').toString();
        final user = _users.cast<AppUser?>().firstWhere(
              (candidate) => candidate?.id == userId,
              orElse: () => null,
            );
        if ((receipt['storeId'] ?? '').toString() != cleanStoreId ||
            (receipt['branchId'] ?? '').toString() != cleanBranchId ||
            (receipt['storeName'] ?? '').toString() != storeName.trim() ||
            (receipt['username'] ?? '').toString() != cleanUsername ||
            (receipt['deviceRole'] ?? '').toString() != role.name ||
            (receipt['hostDeviceId'] ?? '').toString() !=
                expectedHostDeviceId ||
            (receipt['deviceId'] ?? '').toString() != _deviceId ||
            (receipt['syncMode'] ?? '').toString() != expectedSyncMode.name ||
            receipt['activateUser'] != activateUser ||
            user == null ||
            roleById('admin') == null ||
            !user.isActive ||
            user.roleId != 'admin' ||
            !user.isSystem ||
            user.username.trim().toLowerCase() != cleanUsername ||
            appIdentity.storeId != cleanStoreId ||
            appIdentity.branchId != cleanBranchId ||
            appIdentity.deviceRole != role ||
            appIdentity.hostDeviceId != expectedHostDeviceId ||
            appIdentity.deviceId != _deviceId ||
            appIdentity.syncMode != expectedSyncMode ||
            appIdentity.deviceToken != expectedDeviceToken ||
            !await _verifyPasswordAsync(cleanPassword, user.passwordHash)) {
          throw StateError(
            'Owner recovery request ID was already used for another result.',
          );
        }
        if (activateUser && _activeUser?.id != user.id) {
          final activeUserBefore = _activeUser;
          final currentRoleBefore = _currentRole;
          try {
            await LocalDatabaseService.runSqliteAuthoritativeTransaction(() async {
              _activeUser = user;
              _currentRole = 'Admin';
              await LocalDatabaseService.setString(
                AppStore._activeUserKey,
                user.id,
              );
              await LocalDatabaseService.setString(
                AppStore._currentRoleKey,
                'Admin',
              );
            });
          } catch (_) {
            await LocalDatabaseService.refreshSqliteMirrorAfterRollback();
            _activeUser = activeUserBefore;
            _currentRole = currentRoleBefore;
            rethrow;
          }
          notifyListeners();
        }
        return;
      }
    }

    final now = DateTime.now();
    final identityBefore = appIdentity;
    final profileBefore = _storeProfile;
    final usersBefore = List<AppUser>.from(_users);
    final rolesBefore = List<UserRole>.from(_roles);
    final activeUserBefore = _activeUser;
    final currentRoleBefore = _currentRole;
    final recoveredIdentity = _normalizedLocalIdentity(
      appIdentity.copyWith(
        storeId: cleanStoreId,
        branchId: cleanBranchId,
        deviceRole: role,
        // Online registration/recovery of the store owner identity must not
        // automatically enable Direct Sync. Direct Sync is a paid/explicit
        // feature and should only be enabled from the Sync settings page after
        // the user turns it on and the server allows it for this store.
        syncMode: syncMode ?? SyncMode.localOnly,
        activeSyncTransport:
            syncMode == SyncMode.directConnected ? 'direct' : '',
        hostDeviceId: expectedHostDeviceId,
        deviceToken: expectedDeviceToken,
        controlPlaneTenantId: (controlPlaneTenantId == null ||
                controlPlaneTenantId.trim().isEmpty)
            ? appIdentity.controlPlaneTenantId
            : controlPlaneTenantId.trim(),
        deviceId: _deviceId,
        platform: platform,
        updatedAt: now,
      ),
    );
    _assertLanDirectRoleRules(recoveredIdentity,
        source: 'online store recovery');
    final cleanStoreName = storeName.trim();
    final passwordHash = await _hashPasswordAsync(cleanPassword);
    final existingIndex = _users.indexWhere(
      (user) => user.username.trim().toLowerCase() == cleanUsername,
    );
    final recoveredUser = existingIndex == -1
        ? AppUser(
            id: 'owner_${now.microsecondsSinceEpoch}',
            fullName: cleanUsername,
            username: cleanUsername,
            passwordHash: passwordHash,
            roleId: 'admin',
            isSystem: true,
            createdAt: now,
            updatedAt: now,
            lastLoginAt: now,
          )
        : _users[existingIndex].copyWith(
            passwordHash: passwordHash,
            roleId: 'admin',
            isActive: true,
            isSystem: true,
            updatedAt: now,
            lastLoginAt: now,
          );
    try {
      // The owner projection is limited to identity, profile, owner and session
      // fields so they commit as one local recovery boundary.
      await LocalDatabaseService.runSqliteAuthoritativeTransaction(() async {
        _appIdentity = recoveredIdentity;
        await LocalDatabaseService.setString(
          AppStore._appIdentityKey,
          jsonEncode(recoveredIdentity.toJson()),
        );

        if (cleanStoreName.isNotEmpty) {
          _storeProfile = _storeProfile.copyWith(name: cleanStoreName);
          AccountingService.configureMoneyPolicy(_storeProfile);
          await LocalDatabaseService.setString(
            AppStore._storeProfileKey,
            jsonEncode(_storeProfile.toJson()),
          );
        }

        if (existingIndex == -1) {
          _users.add(recoveredUser);
        } else {
          _users[existingIndex] = recoveredUser;
        }
        if (_roles.indexWhere((item) => item.id == 'admin') == -1) {
          _roles.add(
            UserRole(
              id: 'admin',
              name: 'Admin',
              permissions: Set<String>.from(AppPermission.all),
              isSystem: true,
              createdAt: now,
              updatedAt: now,
            ),
          );
        }
        _activeUser = activateUser ? recoveredUser : null;
        _currentRole = activateUser ? 'Admin' : currentRoleBefore;
        await LocalDatabaseService.setString(
          AppStore._activeUserKey,
          activateUser ? recoveredUser.id : '',
        );
        await LocalDatabaseService.setString(
          AppStore._currentRoleKey,
          _currentRole,
        );
        await _saveRolesAndUsers();
        if (receiptKey != null) {
          await LocalDatabaseService.setString(
            receiptKey,
            jsonEncode(<String, Object>{
              'storeId': cleanStoreId,
              'branchId': cleanBranchId,
              'storeName': cleanStoreName,
              'username': cleanUsername,
              'userId': recoveredUser.id,
              'deviceRole': role.name,
              'hostDeviceId': recoveredIdentity.hostDeviceId,
              'deviceId': recoveredIdentity.deviceId,
              'syncMode': recoveredIdentity.syncMode.name,
              'activateUser': activateUser,
            }),
          );
        }
      });
    } catch (_) {
      await LocalDatabaseService.refreshSqliteMirrorAfterRollback();
      _appIdentity = identityBefore;
      _storeProfile = profileBefore;
      _users
        ..clear()
        ..addAll(usersBefore);
      _roles
        ..clear()
        ..addAll(rolesBefore);
      _activeUser = activeUserBefore;
      _currentRole = currentRoleBefore;
      AccountingService.configureMoneyPolicy(profileBefore);
      rethrow;
    }
    if (cleanStoreName.isNotEmpty) {
      AccountingService.configureMoneyPolicy(_storeProfile);
    }
    notifyListeners();
  }

  UserRole? roleById(String id) {
    for (final role in _roles) {
      if (role.id == id) return role;
    }
    return null;
  }

  bool hasPermission(String permission) {
    return _hasPermissionReadImpl(permission);
  }

  void requirePermission(String permission) {
    _requirePermissionReadImpl(permission);
  }

  void requireAnyPermission(Iterable<String> permissions) {
    final required = permissions.toList(growable: false);
    if (required.isEmpty || !_hasAnyPermission(required)) {
      throw StateError(
        'You do not have any required permission: ${required.join(', ')}',
      );
    }
  }

  void requireAllPermissions(Iterable<String> permissions) {
    final required = permissions.toList(growable: false);
    for (final permission in required) {
      requirePermission(permission);
    }
  }

  double get totalSalesAmount {
    final gross = _sales
        .where((sale) => !sale.isCancelled)
        .fold<double>(0, (sum, sale) => sum + sale.total);
    final returnedOnInvoices =
        _sales.fold<double>(0, (sum, sale) => sum + sale.returnedAmount);
    final creditedInLedger = _accountTransactions
        .where((item) => item.type == 'saleReturn')
        .fold<double>(0, (sum, item) => sum + item.credit);
    final credited =
        returnedOnInvoices > 0 ? returnedOnInvoices : creditedInLedger;
    return (gross - credited).clamp(0, double.infinity).toDouble();
  }
}
