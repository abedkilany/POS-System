import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

import 'direct_control_plane_service.dart';
import 'local_database_service.dart';

class AccountDeviceAccessResult {
  const AccountDeviceAccessResult({
    required this.ok,
    this.authorized = false,
    this.suspended = false,
    this.revoked = false,
    this.wipeRequired = false,
    this.authorizationDenied = false,
    this.message = '',
  });

  final bool ok;
  final bool authorized;
  final bool suspended;
  final bool revoked;
  final bool wipeRequired;
  final bool authorizationDenied;
  final String message;
}

class AccountAuthResult {
  const AccountAuthResult({
    required this.ok,
    this.message = '',
    this.accountId = '',
    this.storeId = '',
    this.branchId = '',
    this.subscriptionStatus = '',
    this.username = '',
    this.storeSlug = '',
    this.storeName = '',
    this.loginName = '',
    this.accountType = '',
    this.trialEndsAt,
    this.devicesLimit,
    this.adminToken = '',
    this.accountToken = '',
    this.refreshToken = '',
    this.directSyncEnabled = false,
    this.resetCode = '',
  });

  final bool ok;
  final String message;
  final String accountId;
  final String storeId;
  final String branchId;
  final String subscriptionStatus;
  final String username;
  final String storeSlug;
  final String storeName;
  final String loginName;
  final String accountType;
  final DateTime? trialEndsAt;
  final int? devicesLimit;
  final String adminToken;
  final String accountToken;
  final String refreshToken;
  final bool directSyncEnabled;
  final String resetCode;

  factory AccountAuthResult.fromJson(Map<String, dynamic> json) {
    return AccountAuthResult(
      ok: json['ok'] == true,
      message: (json['message'] ?? json['error'] ?? '').toString(),
      accountId: (json['accountId'] ?? json['account_id'] ?? '').toString(),
      storeId: (json['storeId'] ?? json['store_id'] ?? '').toString(),
      branchId: (json['branchId'] ?? json['branch_id'] ?? '').toString(),
      subscriptionStatus:
          (json['subscriptionStatus'] ?? json['subscription_status'] ?? '')
              .toString(),
      username: (json['username'] ?? '').toString(),
      storeSlug: (json['storeSlug'] ?? json['store_slug'] ?? '').toString(),
      storeName: (json['storeName'] ?? json['store_name'] ?? '').toString(),
      loginName: (json['loginName'] ?? json['login_name'] ?? '').toString(),
      accountType:
          (json['accountType'] ?? json['account_type'] ?? '').toString(),
      trialEndsAt: DateTime.tryParse(
        (json['trialEndsAt'] ?? json['trial_ends_at'] ?? '').toString(),
      ),
      devicesLimit: int.tryParse(
        (json['devicesLimit'] ?? json['devices_limit'] ?? '').toString(),
      ),
      adminToken: (json['adminToken'] ?? json['admin_token'] ?? '').toString(),
      accountToken:
          (json['accountToken'] ?? json['account_token'] ?? '').toString(),
      refreshToken:
          (json['refreshToken'] ?? json['refresh_token'] ?? '').toString(),
      directSyncEnabled: json['directSyncEnabled'] == true ||
          json['direct_sync_enabled'] == true,
      resetCode: (json['resetCode'] ?? json['reset_code'] ?? '').toString(),
    );
  }
}

class AccountAuthCache {
  const AccountAuthCache({
    required this.mode,
    required this.accountId,
    required this.storeId,
    required this.branchId,
    required this.subscriptionStatus,
    this.username = '',
    this.storeSlug = '',
    this.storeName = '',
    this.loginName = '',
    this.accountType = '',
    this.trialEndsAt,
    this.devicesLimit,
    this.adminToken = '',
    this.accountToken = '',
    this.refreshToken = '',
    this.directSyncEnabled = false,
    this.lastVerifiedAt,
  });

  static const key = 'account_auth_cache_v1';
  static const _adminTokenSecureKey = 'account_auth_admin_token_v1';
  static const _accountTokenSecureKey = 'account_auth_account_token_v1';
  static const _refreshTokenSecureKey = 'account_auth_refresh_token_v1';
  static const _pendingRefreshRequestKey = 'account_auth_refresh_pending_v1';
  static const _pendingRegistrationIntentPrefix = 'account_auth_registration_intent_v1_';
  static const _pendingPasswordChangeKey = 'account_password_change_pending_v1';
  static const _legacySecretMigrationMarkerKey =
      'account_auth_secret_migration_pending_v1';
  static final Random _requestIdRandom = Random.secure();
  static Future<void> _credentialMutationTail = Future<void>.value();
  static final Map<String, Future<String>> _pendingRefreshRequestIds =
      <String, Future<String>>{};
  static final Map<String, Future<String>> _pendingRegistrationRequestIds =
      <String, Future<String>>{};

  static Future<T> _serializeCredentialMutation<T>(
    Future<T> Function() action,
  ) {
    final operation = _credentialMutationTail.then<T>((_) => action());
    _credentialMutationTail = operation
        .then<void>((_) {})
        .catchError((_) {});
    return operation;
  }

  final String mode;
  final String accountId;
  final String storeId;
  final String branchId;
  final String subscriptionStatus;
  final String username;
  final String storeSlug;
  final String storeName;
  final String loginName;
  final String accountType;
  final DateTime? trialEndsAt;
  final int? devicesLimit;
  final String adminToken;
  final String accountToken;
  final String refreshToken;
  final bool directSyncEnabled;
  final DateTime? lastVerifiedAt;

  AccountAuthCache copyWith({
    String? mode,
    String? accountId,
    String? storeId,
    String? branchId,
    String? subscriptionStatus,
    String? username,
    String? storeSlug,
    String? storeName,
    String? loginName,
    String? accountType,
    DateTime? trialEndsAt,
    bool clearTrialEndsAt = false,
    int? devicesLimit,
    bool clearDevicesLimit = false,
    String? adminToken,
    String? accountToken,
    String? refreshToken,
    bool? directSyncEnabled,
    DateTime? lastVerifiedAt,
    bool clearLastVerifiedAt = false,
  }) {
    return AccountAuthCache(
      mode: mode ?? this.mode,
      accountId: accountId ?? this.accountId,
      storeId: storeId ?? this.storeId,
      branchId: branchId ?? this.branchId,
      subscriptionStatus: subscriptionStatus ?? this.subscriptionStatus,
      username: username ?? this.username,
      storeSlug: storeSlug ?? this.storeSlug,
      storeName: storeName ?? this.storeName,
      loginName: loginName ?? this.loginName,
      accountType: accountType ?? this.accountType,
      trialEndsAt: clearTrialEndsAt ? null : trialEndsAt ?? this.trialEndsAt,
      devicesLimit:
          clearDevicesLimit ? null : devicesLimit ?? this.devicesLimit,
      adminToken: adminToken ?? this.adminToken,
      accountToken: accountToken ?? this.accountToken,
      refreshToken: refreshToken ?? this.refreshToken,
      directSyncEnabled: directSyncEnabled ?? this.directSyncEnabled,
      lastVerifiedAt:
          clearLastVerifiedAt ? null : lastVerifiedAt ?? this.lastVerifiedAt,
    );
  }

  Map<String, dynamic> toJson() => {
        'mode': mode,
        'accountId': accountId,
        'storeId': storeId,
        'branchId': branchId,
        'subscriptionStatus': subscriptionStatus,
        'username': username,
        'storeSlug': storeSlug,
        'storeName': storeName,
        'loginName': loginName,
        'accountType': accountType,
        'trialEndsAt': trialEndsAt?.toIso8601String() ?? '',
        'devicesLimit': devicesLimit,
        'lastVerifiedAt': lastVerifiedAt?.toIso8601String() ?? '',
        'directSyncEnabled': directSyncEnabled,
      };

  static AccountAuthCache? load() {
    final raw = LocalDatabaseService.getString(key);
    if (raw == null || raw.trim().isEmpty) return null;
    try {
      final json = jsonDecode(raw);
      if (json is! Map) return null;
      return AccountAuthCache(
        mode: (json['mode'] ?? '').toString(),
        accountId: (json['accountId'] ?? '').toString(),
        storeId: (json['storeId'] ?? '').toString(),
        branchId: (json['branchId'] ?? '').toString(),
        subscriptionStatus: (json['subscriptionStatus'] ?? '').toString(),
        username: (json['username'] ?? '').toString(),
        storeSlug: (json['storeSlug'] ?? '').toString(),
        storeName: (json['storeName'] ?? '').toString(),
        loginName: (json['loginName'] ?? '').toString(),
        accountType: (json['accountType'] ?? '').toString(),
        trialEndsAt: DateTime.tryParse((json['trialEndsAt'] ?? '').toString()),
        devicesLimit: int.tryParse((json['devicesLimit'] ?? '').toString()),
        lastVerifiedAt:
            DateTime.tryParse((json['lastVerifiedAt'] ?? '').toString()),
        adminToken: LocalDatabaseService.getSecureString(_adminTokenSecureKey) ??
            (json['adminToken'] ?? '').toString(),
        accountToken:
            LocalDatabaseService.getSecureString(_accountTokenSecureKey) ??
                (json['accountToken'] ?? '').toString(),
        refreshToken:
            LocalDatabaseService.getSecureString(_refreshTokenSecureKey) ??
                (json['refreshToken'] ?? '').toString(),
        directSyncEnabled: json['directSyncEnabled'] == true ||
            json['direct_sync_enabled'] == true,
      );
    } catch (_) {
      return null;
    }
  }

  static Future<void> save(AccountAuthCache cache) =>
      _serializeCredentialMutation(() async {
        await Future.wait(<Future<void>>[
          LocalDatabaseService.setSecureString(
            _adminTokenSecureKey,
            cache.adminToken,
          ),
          LocalDatabaseService.setSecureString(
            _accountTokenSecureKey,
            cache.accountToken,
          ),
          LocalDatabaseService.setSecureString(
            _refreshTokenSecureKey,
            cache.refreshToken,
          ),
        ]);
        await LocalDatabaseService.setString(key, jsonEncode(cache.toJson()));
      });

  static Future<void> saveStrict(AccountAuthCache cache) =>
      _serializeCredentialMutation(() async {
    const tokenKeys = <String>[
      _adminTokenSecureKey,
      _accountTokenSecureKey,
      _refreshTokenSecureKey,
    ];
    final before = <String, String?>{};
    for (final tokenKey in tokenKeys) {
      before[tokenKey] =
          await LocalDatabaseService.readSecureStringStrict(tokenKey);
    }
    final cacheBefore = LocalDatabaseService.getString(key);
    try {
      await LocalDatabaseService.setSecureStringStrict(
        _adminTokenSecureKey,
        cache.adminToken,
      );
      await LocalDatabaseService.setSecureStringStrict(
        _accountTokenSecureKey,
        cache.accountToken,
      );
      await LocalDatabaseService.setSecureStringStrict(
        _refreshTokenSecureKey,
        cache.refreshToken,
      );
      await LocalDatabaseService.setString(key, jsonEncode(cache.toJson()));
    } catch (error, stackTrace) {
      Object? rollbackError;
      for (final tokenKey in tokenKeys) {
        try {
          await LocalDatabaseService.setSecureStringStrict(
            tokenKey,
            before[tokenKey] ?? '',
          );
        } catch (error) {
          rollbackError ??= error;
        }
      }
      try {
        if (cacheBefore == null) {
          await LocalDatabaseService.deleteString(key);
        } else {
          await LocalDatabaseService.setString(key, cacheBefore);
        }
      } catch (error) {
        rollbackError ??= error;
      }
      if (rollbackError != null) {
        Error.throwWithStackTrace(
          StateError(
            'Authentication cache publication failed and its preimage could '
            'not be fully restored: $rollbackError',
          ),
          stackTrace,
        );
      }
      Error.throwWithStackTrace(error, stackTrace);
    }
      });

  static Future<String> ensurePendingRefreshRequestId(
    AccountAuthCache cache,
  ) {
    final scopeKey = _refreshRequestScopeKey(cache);
    var stored = _readPendingRefreshRequest();
    if (stored == null) {
      final legacyRequestId = _legacyPendingRefreshRequestId();
      if (legacyRequestId.isNotEmpty) {
        stored = <String, dynamic>{
          'scopeKey': scopeKey,
          'requestId': legacyRequestId,
        };
        return LocalDatabaseService.setString(
          _pendingRefreshRequestKey,
          jsonEncode(stored),
        ).then((_) => legacyRequestId);
      }
    }
    if (stored?['scopeKey'] == scopeKey &&
        (stored?['requestId'] ?? '').toString().trim().isNotEmpty) {
      return Future<String>.value(stored!['requestId'].toString());
    }
    final pending = _pendingRefreshRequestIds[scopeKey];
    if (pending != null) return pending;
    late final Future<String> created;
    created = _persistPendingRefreshRequestId(scopeKey).whenComplete(() {
      if (identical(_pendingRefreshRequestIds[scopeKey], created)) {
        _pendingRefreshRequestIds.remove(scopeKey);
      }
    });
    _pendingRefreshRequestIds[scopeKey] = created;
    return created;
  }

  static Future<String> _persistPendingRefreshRequestId(String scopeKey) async {
    final stored = _readPendingRefreshRequest();
    if (stored?['scopeKey'] == scopeKey &&
        (stored?['requestId'] ?? '').toString().trim().isNotEmpty) {
      return stored!['requestId'].toString();
    }
    final requestId = 'session-refresh-${DateTime.now().microsecondsSinceEpoch}-'
        '${_requestIdRandom.nextInt(1 << 32).toRadixString(16)}';
    await LocalDatabaseService.setString(
      _pendingRefreshRequestKey,
      jsonEncode(<String, String>{
        'scopeKey': scopeKey,
        'requestId': requestId,
      }),
    );
    return requestId;
  }

  static String _refreshRequestScopeKey(AccountAuthCache cache) =>
      jsonEncode(<String>[
        cache.accountId,
        cache.storeId,
        cache.branchId,
        sha256.convert(utf8.encode(cache.refreshToken)).toString(),
      ]);

  static String _registrationScope(String username, String storeName) =>
      jsonEncode(<String>[
        username.trim().toLowerCase(),
        storeName.trim().toLowerCase(),
      ]);

  static String _registrationIntentKey(String scope) =>
      '$_pendingRegistrationIntentPrefix${sha256.convert(utf8.encode(scope))}';

  /// Returns the durable, nonsecret operation ID for the current registration
  /// intent. It remains until the remote receipt has been projected locally.
  static Future<String> pendingRegistrationRequestId({
    required String username,
    required String storeName,
  }) async {
    final scope = _registrationScope(username, storeName);
    final key = _registrationIntentKey(scope);
    final raw = LocalDatabaseService.getString(key);
    if (raw != null && raw.trim().isNotEmpty) {
      try {
        final stored = jsonDecode(raw) as Map<String, dynamic>;
        if (stored['scope'] == scope &&
            (stored['requestId'] ?? '').toString().isNotEmpty) {
          return stored['requestId'].toString();
        }
      } catch (_) {
        // Replace malformed nonsecret intent metadata with a fresh operation ID.
      }
    }
    final pending = _pendingRegistrationRequestIds[scope];
    if (pending != null) return pending;
    late final Future<String> created;
    created = _persistRegistrationRequestId(scope).whenComplete(() {
      if (identical(_pendingRegistrationRequestIds[scope], created)) {
        _pendingRegistrationRequestIds.remove(scope);
      }
    });
    _pendingRegistrationRequestIds[scope] = created;
    return created;
  }

  static Future<String> _persistRegistrationRequestId(String scope) async {
    final requestId = 'registration-${DateTime.now().microsecondsSinceEpoch}-'
        '${_requestIdRandom.nextInt(1 << 32).toRadixString(16)}';
    await LocalDatabaseService.setString(
      _registrationIntentKey(scope),
      jsonEncode(<String, String>{'scope': scope, 'requestId': requestId}),
    );
    return requestId;
  }

  static Future<void> clearPendingRegistrationRequestId({
    required String username,
    required String storeName,
    required String requestId,
  }) async {
    final scope = _registrationScope(username, storeName);
    final key = _registrationIntentKey(scope);
    final raw = LocalDatabaseService.getString(key);
    if (raw == null || raw.trim().isEmpty) return;
    try {
      final stored = jsonDecode(raw) as Map<String, dynamic>;
      if (stored['scope'] == scope && stored['requestId'] == requestId) {
        await LocalDatabaseService.deleteString(key);
      }
    } catch (_) {
      // Keep malformed metadata visible for a later explicit recovery attempt.
    }
  }

  static Map<String, dynamic>? _readPendingRefreshRequest() {
    final raw = LocalDatabaseService.getString(_pendingRefreshRequestKey);
    if (raw == null || raw.trim().isEmpty) return null;
    try {
      final value = jsonDecode(raw);
      return value is Map ? Map<String, dynamic>.from(value) : null;
    } catch (_) {
      return null;
    }
  }

  static String _legacyPendingRefreshRequestId() {
    final raw = LocalDatabaseService.getString(key);
    if (raw == null || raw.trim().isEmpty) return '';
    try {
      final value = jsonDecode(raw);
      return value is Map
          ? (value['pendingRefreshRequestId'] ?? '').toString().trim()
          : '';
    } catch (_) {
      return '';
    }
  }

  static Future<String> loadPendingRefreshRequestId() async =>
      (_readPendingRefreshRequest()?['requestId'] ?? '').toString();

  static Future<void> clearPendingRefreshRequestId({String requestId = ''}) async {
    final stored = _readPendingRefreshRequest();
    if (stored == null) return;
    if (requestId.trim().isNotEmpty &&
        stored['requestId'].toString() != requestId.trim()) {
      return;
    }
    await LocalDatabaseService.deleteString(_pendingRefreshRequestKey);
  }

  /// Moves tokens written by older builds out of the local database and into
  /// platform secure storage. This routine is idempotent.
  static Map<String, dynamic>? _readLegacySecretMigrationMarker() {
    final raw = LocalDatabaseService.getString(_legacySecretMigrationMarkerKey);
    if (raw == null || raw.trim().isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      return decoded is Map ? Map<String, dynamic>.from(decoded) : null;
    } catch (_) {
      return null;
    }
  }

  static Future<void> migrateLegacySecrets() =>
      _serializeCredentialMutation(() async {
        await LocalDatabaseService.initializeSecureStorage();
        final raw = LocalDatabaseService.getString(key);
        final marker = _readLegacySecretMigrationMarker();
        if (raw == null || raw.trim().isEmpty) {
          try {
            await _clearVerifiedLegacySecretMigrationMarker(marker);
          } catch (_) {
            // Keep the nonsecret marker if physical verification is unavailable.
          }
          return;
        }
        try {
          final decoded = jsonDecode(raw);
          if (decoded is! Map) return;
          final json = Map<String, dynamic>.from(decoded);
          const legacyEntries = <String, String>{
            'adminToken': _adminTokenSecureKey,
            'accountToken': _accountTokenSecureKey,
            'refreshToken': _refreshTokenSecureKey,
          };
          final hasLegacySecretFields =
              legacyEntries.keys.any(json.containsKey);
          if (!hasLegacySecretFields) {
            await _clearVerifiedLegacySecretMigrationMarker(marker);
            return;
          }

          final requiredKeys = legacyEntries.entries
              .where((entry) =>
                  (json[entry.key] ?? '').toString().trim().isNotEmpty)
              .map((entry) => entry.value)
              .toList(growable: false);
          final accountId = (json['accountId'] ?? '').toString();
          String markerJson(String phase) => jsonEncode(<String, Object?>{
                'version': 1,
                'accountId': accountId,
                'storeId': (json['storeId'] ?? '').toString(),
                'branchId': (json['branchId'] ?? '').toString(),
                'phase': phase,
                'keys': requiredKeys,
              });

          // This marker contains only scope and key names. The legacy source
          // remains untouched until all required physical secure-store reads
          // confirm their writes.
          await LocalDatabaseService.setString(
            _legacySecretMigrationMarkerKey,
            markerJson('copying'),
          );
          for (final entry in legacyEntries.entries) {
            final legacyValue = (json[entry.key] ?? '').toString().trim();
            if (legacyValue.isEmpty) continue;
            final protectedBefore =
                await LocalDatabaseService.readSecureStringStrict(entry.value);
            final expected = protectedBefore?.trim().isNotEmpty == true
                ? protectedBefore!.trim()
                : legacyValue;
            if (protectedBefore?.trim().isNotEmpty != true) {
              await LocalDatabaseService.setSecureStringStrict(
                entry.value,
                expected,
              );
            }
            final protectedAfter =
                await LocalDatabaseService.readSecureStringStrict(entry.value);
            if (protectedAfter?.trim() != expected) {
              throw StateError('Protected credential verification failed.');
            }
          }

          await LocalDatabaseService.setString(
            _legacySecretMigrationMarkerKey,
            markerJson('verified'),
          );
          if (LocalDatabaseService.getString(key) != raw) return;
          json
            ..remove('adminToken')
            ..remove('accountToken')
            ..remove('refreshToken');
          await LocalDatabaseService.setString(key, jsonEncode(json));
          await LocalDatabaseService.deleteString(
            _legacySecretMigrationMarkerKey,
          );
        } catch (_) {
          // The durable marker and the untouched legacy source let startup
          // retry without writing any credential back to plaintext JSON.
        }
      });

  static Future<void> _clearVerifiedLegacySecretMigrationMarker(
    Map<String, dynamic>? marker,
  ) async {
    if (marker?['version'] != 1 || marker?['phase'] != 'verified') return;
    final keys = marker?['keys'];
    if (keys is List) {
      const allowedKeys = <String>{
        _adminTokenSecureKey,
        _accountTokenSecureKey,
        _refreshTokenSecureKey,
      };
      for (final item in keys) {
        final secureKey = item.toString();
        if (!allowedKeys.contains(secureKey)) return;
        final protected =
            await LocalDatabaseService.readSecureStringStrict(secureKey);
        if (protected == null || protected.trim().isEmpty) return;
      }
    }
    await LocalDatabaseService.deleteString(_legacySecretMigrationMarkerKey);
  }

  static Future<void> clear() => _serializeCredentialMutation(() async {
        await Future.wait(<Future<void>>[
          LocalDatabaseService.deleteSecureString(_adminTokenSecureKey),
          LocalDatabaseService.deleteSecureString(_accountTokenSecureKey),
          LocalDatabaseService.deleteSecureString(_refreshTokenSecureKey),
        ]);
        await LocalDatabaseService.deleteString(key);
        await LocalDatabaseService.deleteString(
          _legacySecretMigrationMarkerKey,
        );
      });

  /// Clears authentication credentials without publishing a partial secure
  /// storage deletion. Callers that also publish session state should use this
  /// strict path and keep that state unchanged when it throws.
  static Future<void> clearStrict() => _serializeCredentialMutation(() async {
    const tokenKeys = <String>[
      _adminTokenSecureKey,
      _accountTokenSecureKey,
      _refreshTokenSecureKey,
    ];
    final before = <String, String?>{};
    for (final tokenKey in tokenKeys) {
      before[tokenKey] =
          await LocalDatabaseService.readSecureStringStrict(tokenKey);
    }
    final cacheBefore = LocalDatabaseService.getString(key);
    final pendingBefore =
        LocalDatabaseService.getString(_pendingRefreshRequestKey);
    final migrationMarkerBefore =
        LocalDatabaseService.getString(_legacySecretMigrationMarkerKey);

    try {
      for (final tokenKey in tokenKeys) {
        await LocalDatabaseService.setSecureStringStrict(tokenKey, '');
      }
      await LocalDatabaseService.deleteString(key);
      await LocalDatabaseService.deleteString(_pendingRefreshRequestKey);
      await LocalDatabaseService.deleteString(_legacySecretMigrationMarkerKey);
    } catch (error, stackTrace) {
      Object? rollbackError;
      for (final tokenKey in tokenKeys) {
        try {
          await LocalDatabaseService.setSecureStringStrict(
            tokenKey,
            before[tokenKey] ?? '',
          );
        } catch (error) {
          rollbackError ??= error;
        }
      }
      if (cacheBefore != null) {
        try {
          await LocalDatabaseService.setString(key, cacheBefore);
        } catch (error) {
          rollbackError ??= error;
        }
      }
      try {
        if (pendingBefore == null) {
          await LocalDatabaseService.deleteString(_pendingRefreshRequestKey);
        } else {
          await LocalDatabaseService.setString(
            _pendingRefreshRequestKey,
            pendingBefore,
          );
        }
      } catch (error) {
        rollbackError ??= error;
      }
      try {
        if (migrationMarkerBefore == null) {
          await LocalDatabaseService.deleteString(_legacySecretMigrationMarkerKey);
        } else {
          await LocalDatabaseService.setString(
            _legacySecretMigrationMarkerKey,
            migrationMarkerBefore,
          );
        }
      } catch (error) {
        rollbackError ??= error;
      }
      if (rollbackError != null) {
        Error.throwWithStackTrace(
          StateError(
            'Authentication cleanup failed and its preimage could not be '
            'fully restored (${rollbackError.runtimeType}).',
          ),
          stackTrace,
        );
      }
      Error.throwWithStackTrace(error, stackTrace);
    }
      });
}

class AdminSubscribersResult {
  const AdminSubscribersResult({
    required this.ok,
    this.message = '',
    this.summary = const <String, dynamic>{},
    this.subscribers = const <AdminSubscriber>[],
  });

  final bool ok;
  final String message;
  final Map<String, dynamic> summary;
  final List<AdminSubscriber> subscribers;
}

class AdminSubscriber {
  const AdminSubscriber({
    required this.accountId,
    required this.storeId,
    required this.subscriptionId,
    required this.username,
    required this.fullName,
    required this.storeSlug,
    required this.storeName,
    required this.plan,
    required this.subscriptionStatus,
    required this.accountStatus,
    required this.devicesLimit,
    required this.deviceCount,
    required this.directSyncEnabled,
    this.trialEndsAt,
    this.createdAt,
    this.lastSeenAt,
  });

  final String accountId;
  final String storeId;
  final String subscriptionId;
  final String username;
  final String fullName;
  final String storeSlug;
  final String storeName;
  final String plan;
  final String subscriptionStatus;
  final String accountStatus;
  final int devicesLimit;
  final int deviceCount;
  final bool directSyncEnabled;
  final DateTime? trialEndsAt;
  final DateTime? createdAt;
  final DateTime? lastSeenAt;

  String get loginName => storeSlug.isEmpty ? username : '$username@$storeSlug';

  factory AdminSubscriber.fromJson(Map<String, dynamic> json) {
    return AdminSubscriber(
      accountId: (json['account_id'] ?? json['accountId'] ?? '').toString(),
      storeId: (json['store_id'] ?? json['storeId'] ?? '').toString(),
      subscriptionId:
          (json['subscription_id'] ?? json['subscriptionId'] ?? '').toString(),
      username: (json['username'] ?? '').toString(),
      fullName: (json['full_name'] ?? json['fullName'] ?? '').toString(),
      storeSlug: (json['store_slug'] ?? json['storeSlug'] ?? '').toString(),
      storeName: (json['store_name'] ?? json['storeName'] ?? '').toString(),
      plan: (json['plan'] ?? '').toString(),
      subscriptionStatus:
          (json['subscription_status'] ?? json['subscriptionStatus'] ?? '')
              .toString(),
      accountStatus:
          (json['account_status'] ?? json['accountStatus'] ?? '').toString(),
      devicesLimit: int.tryParse(
              (json['devices_limit'] ?? json['devicesLimit'] ?? '0')
                  .toString()) ??
          0,
      deviceCount: int.tryParse(
              (json['device_count'] ?? json['deviceCount'] ?? '0')
                  .toString()) ??
          0,
      directSyncEnabled: json['direct_sync_enabled'] == true ||
          json['directSyncEnabled'] == true,
      trialEndsAt: DateTime.tryParse(
          (json['trial_ends_at'] ?? json['trialEndsAt'] ?? '').toString()),
      createdAt: DateTime.tryParse(
          (json['account_created_at'] ?? json['createdAt'] ?? '').toString()),
      lastSeenAt: DateTime.tryParse(
          (json['last_seen_at'] ?? json['lastSeenAt'] ?? '').toString()),
    );
  }
}

class AccountAuthService {
  AccountAuthService({http.Client? client}) : _client = client ?? http.Client();

  static const _defaultApiBaseUrl = String.fromEnvironment(
    'PUBLIC_API_BASE_URL',
    defaultValue: 'https://ventioapp.com',
  );

  final http.Client _client;

  Uri _endpoint(String path) {
    final settings = VpsControlPlaneSettings.load();
    final baseUrl = settings.apiBaseUrl.trim().isEmpty
        ? _defaultApiBaseUrl
        : settings.apiBaseUrl.trim();
    return settings.copyWith(apiBaseUrl: baseUrl).endpoint(path);
  }

  Future<AccountAuthResult> register({
    required String username,
    required String password,
    required String fullName,
    required String storeName,
    required String requestId,
  }) async {
    final response = await _client.post(
      _endpoint('/api/auth/register'),
      headers: const {'Content-Type': 'application/json'},
      body: jsonEncode({
        'username': username.trim().toLowerCase(),
        'password': password,
        'fullName': fullName.trim(),
        'storeName': storeName.trim().toLowerCase(),
        'trialDays': 14,
        'requestId': requestId.trim(),
      }),
    );
    return _decode(response);
  }

  Future<AccountAuthResult> login({
    required String username,
    required String password,
  }) async {
    final response = await _client.post(
      _endpoint('/api/auth/login'),
      headers: const {'Content-Type': 'application/json'},
      body: jsonEncode({
        'username': username.trim().toLowerCase(),
        'password': password,
      }),
    );
    return _decode(response);
  }

  Future<AccountAuthResult> refreshSession({
    required String accountToken,
    String refreshToken = '',
    String requestId = '',
    String accountId = '',
    String storeId = '',
    String branchId = '',
  }) async {
    if (accountToken.trim().isEmpty && refreshToken.trim().isEmpty) {
      return const AccountAuthResult(
        ok: false,
        message: 'Online account session is missing.',
      );
    }
    final response = refreshToken.trim().isNotEmpty
        ? await _client.post(
            _endpoint('/api/auth/session'),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({
              'refreshToken': refreshToken.trim(),
              if (requestId.trim().isNotEmpty) 'requestId': requestId.trim(),
              if (requestId.trim().isNotEmpty) 'accountId': accountId.trim(),
              if (requestId.trim().isNotEmpty) 'storeId': storeId.trim(),
              if (requestId.trim().isNotEmpty) 'branchId': branchId.trim(),
            }),
          )
        : await _client.get(
            _endpoint('/api/auth/session'),
            headers: {
              'Accept': 'application/json',
              'Authorization': 'Bearer ${accountToken.trim()}',
            },
          );
    return _decode(response);
  }

  static String _supportResetIntentKey(String loginName) =>
      'support_password_reset_intent_v1_'
      '${sha256.convert(utf8.encode(loginName.trim().toLowerCase()))}';

  static Future<String> pendingSupportPasswordResetIntent(String loginName) async {
    final key = _supportResetIntentKey(loginName);
    final saved = LocalDatabaseService.getString(key)?.trim() ?? '';
    if (saved.isNotEmpty) return saved;
    final random = Random.secure();
    final requestId = List.generate(24, (_) => random.nextInt(256))
        .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
        .join();
    await LocalDatabaseService.setString(key, requestId);
    return requestId;
  }

  static Future<void> completeSupportPasswordResetIntent({
    required String loginName,
    required String requestId,
  }) async {
    final key = _supportResetIntentKey(loginName);
    if (LocalDatabaseService.getString(key) == requestId) {
      await LocalDatabaseService.deleteString(key);
    }
  }

  Future<AccountAuthResult> confirmSupportPasswordReset({
    required String loginName,
    required String resetCode,
    required String newPassword,
    String requestId = '',
  }) async {
    final response = await _client.post(
      _endpoint('/api/auth/password-reset'),
      headers: const {'Content-Type': 'application/json'},
      body: jsonEncode({
        'loginName': loginName.trim().toLowerCase(),
        'resetCode': resetCode.trim().toUpperCase(),
        'newPassword': newPassword,
        if (requestId.isNotEmpty) 'requestId': requestId,
      }),
    );
    final result = _decode(response);
    if (!result.ok &&
        requestId.isNotEmpty &&
        response.statusCode >= 400 &&
        response.statusCode < 500 &&
        response.statusCode != 408 &&
        response.statusCode != 429) {
      await completeSupportPasswordResetIntent(
        loginName: loginName,
        requestId: requestId,
      );
    }
    return result;
  }

  Future<void> logout(
      {String accountToken = '', String refreshToken = ''}) async {
    if (accountToken.trim().isEmpty && refreshToken.trim().isEmpty) return;
    final response = await _client.post(
      _endpoint('/api/auth/logout'),
      headers: {
        'Content-Type': 'application/json',
        if (accountToken.trim().isNotEmpty)
          'Authorization': 'Bearer ${accountToken.trim()}',
      },
      body: jsonEncode({'refreshToken': refreshToken.trim()}),
    );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw StateError('Remote logout was not confirmed (${response.statusCode}).');
    }
    final payload = jsonDecode(response.body);
    if (payload is! Map || payload['ok'] != true) {
      throw StateError('Remote logout was not confirmed.');
    }
  }

  Future<AccountAuthResult> changePassword({
    required String accountToken,
    required String currentPassword,
    required String newPassword,
    required String accountId,
    required String storeId,
    required String branchId,
  }) async {
    if (accountToken.trim().isEmpty) {
      return const AccountAuthResult(
        ok: false,
        message: 'Online account session is missing.',
      );
    }
    final scopeKey = jsonEncode(<String>[
      accountId.trim(), storeId.trim(), branchId.trim(),
    ]);
    final requestId = await _ensurePendingPasswordChangeRequestId(scopeKey);
    final response = await _client.post(
      _endpoint('/api/account/change-password'),
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer ${accountToken.trim()}',
      },
      body: jsonEncode({
        'currentPassword': currentPassword,
        'newPassword': newPassword,
        'requestId': requestId,
        'accountId': accountId.trim(),
        'storeId': storeId.trim(),
        'branchId': branchId.trim(),
      }),
    );
    final result = _decode(response);
    if (!result.ok && response.statusCode >= 400 && response.statusCode < 500) {
      await _clearPendingPasswordChangeRequestId(requestId: requestId);
    }
    return result;
  }

  static Map<String, dynamic>? _readPendingPasswordChangeRequest() {
    final raw = LocalDatabaseService.getString(
      AccountAuthCache._pendingPasswordChangeKey,
    );
    if (raw == null || raw.trim().isEmpty) return null;
    try {
      final value = jsonDecode(raw);
      return value is Map ? Map<String, dynamic>.from(value) : null;
    } catch (_) {
      return null;
    }
  }

  static Future<String> _ensurePendingPasswordChangeRequestId(
    String scopeKey,
  ) async {
    final stored = _readPendingPasswordChangeRequest();
    if (stored?['scopeKey'] == scopeKey &&
        (stored?['requestId'] ?? '').toString().trim().isNotEmpty) {
      return stored!['requestId'].toString();
    }
    final requestId = 'owner-password-${DateTime.now().microsecondsSinceEpoch}-'
        '${AccountAuthCache._requestIdRandom.nextInt(1 << 32).toRadixString(16)}';
    await LocalDatabaseService.setString(
      AccountAuthCache._pendingPasswordChangeKey,
      jsonEncode(<String, String>{'scopeKey': scopeKey, 'requestId': requestId}),
    );
    return requestId;
  }

  static Future<void> clearPendingPasswordChangeRequestId() =>
      _clearPendingPasswordChangeRequestId();

  static Future<void> _clearPendingPasswordChangeRequestId({
    String requestId = '',
  }) async {
    final stored = _readPendingPasswordChangeRequest();
    if (stored == null) return;
    if (requestId.isNotEmpty && stored['requestId'].toString() != requestId) {
      return;
    }
    await LocalDatabaseService.deleteString(
      AccountAuthCache._pendingPasswordChangeKey,
    );
  }

  Future<AccountAuthResult> updateOwnerProfile({
    required String accountToken,
    required String username,
    required String fullName,
    String? newPassword,
  }) async {
    if (accountToken.trim().isEmpty) {
      return const AccountAuthResult(
        ok: false,
        message: 'Online account session is missing.',
      );
    }
    final body = <String, dynamic>{
      'username': username.trim().toLowerCase(),
      'fullName': fullName.trim(),
    };
    final cleanPassword = newPassword?.trim() ?? '';
    if (cleanPassword.isNotEmpty) body['newPassword'] = cleanPassword;
    final response = await _client.patch(
      _endpoint('/api/account/owner-profile'),
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer ${accountToken.trim()}',
      },
      body: jsonEncode(body),
    );
    return _decode(response);
  }

  /// Reads only this Client's access status using its pairing device grant.
  /// This endpoint does not mutate the registry or return protected data.
  Future<AccountDeviceAccessResult> checkDeviceAccess({
    required String storeId,
    required String branchId,
    required String deviceId,
    required String deviceToken,
  }) async {
    final cleanStoreId = storeId.trim();
    final cleanBranchId = branchId.trim();
    final cleanDeviceId = deviceId.trim();
    final cleanDeviceToken = deviceToken.trim();
    if (cleanStoreId.isEmpty ||
        cleanBranchId.isEmpty ||
        cleanDeviceId.isEmpty ||
        cleanDeviceToken.isEmpty) {
      return const AccountDeviceAccessResult(
        ok: false,
        message: 'Device access status requires the paired device identity.',
      );
    }
    try {
      final response = await _client.post(
        _endpoint('/api/sync/device-access'),
        headers: const {'Content-Type': 'application/json'},
        body: jsonEncode(<String, String>{
          'storeId': cleanStoreId,
          'branchId': cleanBranchId,
          'deviceId': cleanDeviceId,
          'deviceToken': cleanDeviceToken,
        }),
      ).timeout(const Duration(seconds: 10));
      Map<String, dynamic> body;
      try {
        final decoded = jsonDecode(response.body);
        body = decoded is Map ? Map<String, dynamic>.from(decoded) : {};
      } catch (_) {
        body = <String, dynamic>{};
      }
      if (response.statusCode < 200 ||
          response.statusCode >= 300 ||
          body['ok'] != true) {
        return AccountDeviceAccessResult(
          ok: false,
          authorized: body['authorized'] == true,
          suspended: body['suspended'] == true,
          revoked: body['revoked'] == true,
          wipeRequired: body['wipeRequired'] == true,
          authorizationDenied: response.statusCode == 401 ||
              response.statusCode == 403 ||
              body['authorized'] == false,
          message: (body['error'] ??
                  'Device access status failed (${response.statusCode}).')
              .toString(),
        );
      }
      return AccountDeviceAccessResult(
        ok: true,
        authorized: body['authorized'] == true,
        suspended: body['suspended'] == true,
        revoked: body['revoked'] == true,
        wipeRequired: body['wipeRequired'] == true,
        message: (body['reason'] ?? '').toString(),
      );
    } catch (error) {
      return AccountDeviceAccessResult(
        ok: false,
        message: 'Device access status failed: $error',
      );
    }
  }

  Future<AdminSubscribersResult> fetchAdminSubscribers(
      {required String adminToken}) async {
    if (adminToken.trim().isEmpty) {
      return const AdminSubscribersResult(
          ok: false, message: 'Please sign in again as admin@ventio.');
    }
    final response = await _client.get(
      _endpoint('/api/admin/subscribers'),
      headers: {
        'Accept': 'application/json',
        'Authorization': 'Bearer ${adminToken.trim()}',
      },
    );
    Map<String, dynamic> body = <String, dynamic>{};
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map) body = Map<String, dynamic>.from(decoded);
    } catch (_) {
      body = {'ok': false, 'error': response.body};
    }
    if (response.statusCode < 200 ||
        response.statusCode >= 300 ||
        body['ok'] != true) {
      return AdminSubscribersResult(
        ok: false,
        message: (body['error'] ??
                body['message'] ??
                'Failed to load subscribers (${response.statusCode}).')
            .toString(),
      );
    }
    final rawSubscribers = body['subscribers'];
    final subscribers = rawSubscribers is List
        ? rawSubscribers
            .whereType<Map>()
            .map((item) =>
                AdminSubscriber.fromJson(Map<String, dynamic>.from(item)))
            .toList(growable: false)
        : const <AdminSubscriber>[];
    final summary = body['summary'] is Map
        ? Map<String, dynamic>.from(body['summary'] as Map)
        : const <String, dynamic>{};
    return AdminSubscribersResult(
        ok: true, summary: summary, subscribers: subscribers);
  }

  Future<AccountAuthResult> updateAdminSubscriber({
    required String adminToken,
    required String requestId,
    required AdminSubscriber subscriber,
    required String username,
    required String fullName,
    required String storeName,
    required String storeSlug,
    required String accountStatus,
    required String plan,
    required String subscriptionStatus,
    required int devicesLimit,
    required bool directSyncEnabled,
    required DateTime? trialEndsAt,
  }) async {
    if (adminToken.trim().isEmpty) {
      return const AccountAuthResult(
          ok: false, message: 'Please sign in again as admin@ventio.');
    }
    final response = await _client.patch(
      _endpoint('/api/admin/subscribers'),
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer ${adminToken.trim()}',
      },
      body: jsonEncode({
        'requestId': requestId,
        'accountId': subscriber.accountId,
        'username': username.trim().toLowerCase(),
        'fullName': fullName.trim(),
        'storeName': storeName.trim(),
        'storeSlug': storeSlug.trim().toLowerCase(),
        'accountStatus': accountStatus.trim().toLowerCase(),
        'plan': plan.trim().toLowerCase(),
        'subscriptionStatus': subscriptionStatus.trim().toLowerCase(),
        'devicesLimit': devicesLimit,
        'directSyncEnabled': directSyncEnabled,
        'trialEndsAt': trialEndsAt?.toUtc().toIso8601String() ?? '',
      }),
    );
    return _decode(response);
  }

  Future<AccountAuthResult> createAdminPasswordReset({
    required String adminToken,
    required String requestId,
    required AdminSubscriber subscriber,
    String reason = '',
  }) async {
    if (adminToken.trim().isEmpty) {
      return const AccountAuthResult(
          ok: false, message: 'Please sign in again as admin@ventio.');
    }
    final response = await _client.post(
      _endpoint('/api/admin/password-reset'),
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer ${adminToken.trim()}',
      },
      body: jsonEncode({
        'requestId': requestId,
        'accountId': subscriber.accountId,
        'reason': reason.trim(),
      }),
    );
    return _decode(response);
  }

  Future<AccountAuthResult> deleteAdminSubscriber({
    required String adminToken,
    required String requestId,
    required AdminSubscriber subscriber,
  }) async {
    if (adminToken.trim().isEmpty) {
      return const AccountAuthResult(
          ok: false, message: 'Please sign in again as admin@ventio.');
    }
    final response = await _client.delete(
      _endpoint('/api/admin/subscribers'),
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer ${adminToken.trim()}',
      },
      body: jsonEncode({
        'requestId': requestId,
        'accountId': subscriber.accountId,
      }),
    );
    return _decode(response);
  }

  AccountAuthResult _decode(http.Response response) {
    Map<String, dynamic> body = <String, dynamic>{};
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map) body = Map<String, dynamic>.from(decoded);
    } catch (_) {
      body = {'ok': false, 'error': response.body};
    }
    final result = AccountAuthResult.fromJson(body);
    if (response.statusCode >= 200 && response.statusCode < 300 && result.ok) {
      return result;
    }
    return AccountAuthResult(
      ok: false,
      message: result.message.isEmpty
          ? 'Online account request failed (${response.statusCode}).'
          : result.message,
      accountId: result.accountId,
      storeId: result.storeId,
      branchId: result.branchId,
      subscriptionStatus: result.subscriptionStatus,
      username: result.username,
      storeSlug: result.storeSlug,
      storeName: result.storeName,
      loginName: result.loginName,
      accountType: result.accountType,
      trialEndsAt: result.trialEndsAt,
      devicesLimit: result.devicesLimit,
      adminToken: result.adminToken,
      accountToken: result.accountToken,
      refreshToken: result.refreshToken,
      directSyncEnabled: result.directSyncEnabled,
    );
  }

  static Future<AccountAuthCache> cacheOnlineResult(
    AccountAuthResult result, {
    required String mode,
    String completedRefreshRequestId = '',
  }) async {
    final existing = AccountAuthCache.load();
    final cache = AccountAuthCache(
      mode: mode,
      accountId: result.accountId,
      storeId: result.storeId,
      branchId: result.branchId,
      subscriptionStatus: result.subscriptionStatus,
      username: result.username,
      storeSlug: result.storeSlug,
      storeName: result.storeName,
      loginName: result.loginName,
      accountType: result.accountType,
      trialEndsAt: result.trialEndsAt,
      devicesLimit: result.devicesLimit,
      adminToken: result.adminToken.isNotEmpty
          ? result.adminToken
          : (existing?.adminToken ?? ''),
      accountToken: result.accountToken.isNotEmpty
          ? result.accountToken
          : (existing?.accountToken ?? ''),
      refreshToken: result.refreshToken.isNotEmpty
          ? result.refreshToken
          : (existing?.refreshToken ?? ''),
      directSyncEnabled: result.directSyncEnabled,
      lastVerifiedAt: DateTime.now(),
    );
    await AccountAuthCache.saveStrict(cache);
    await AccountAuthCache.clearPendingRefreshRequestId(
      requestId: completedRefreshRequestId,
    );
    return cache;
  }
}
