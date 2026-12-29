import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'package:ventio/core/contracts/application_session.dart';
import '../../models/app_identity.dart';
import '../../models/app_user.dart';
import '../../models/catalog_item.dart';
import '../../models/user_role.dart';
import '../repositories/business_repositories.dart';
import '../services/local_database_service.dart';
import '../services/password_hashing.dart';
import '../storage/sqlite/business_sqlite_store.dart';
import '../storage/sqlite/sqlite_migration_manager.dart';

class StoreBootstrapService {
  StoreBootstrapService._();

  static const _setupReceiptPrefix = 'initial_admin_setup_receipt_v1_';

  static String _setupReceiptKey(String requestId) =>
      '$_setupReceiptPrefix${sha256.convert(utf8.encode(requestId))}';

  static Future<AppUser?> _findUserById(
    ApplicationSession store,
    String userId,
  ) async {
    for (final user in store.security.users) {
      if (user.id == userId) return user;
    }
    final activeUser = store.security.activeUser;
    if (activeUser?.id == userId) return activeUser;
    final database = SqliteMigrationManager.database;
    if (database == null) return null;
    for (final user in await BusinessSqliteStore.readUsers(database)) {
      if (user.id == userId) return user;
    }
    return null;
  }

  static Future<void> completeInitialAdminSetup(
    ApplicationSession store, {
    required String fullName,
    required String username,
    required String password,
    required String requestId,
  }) async {
    final cleanName = fullName.trim().isEmpty ? 'Admin' : fullName.trim();
    final cleanUsername = username.trim().toLowerCase();
    final cleanPassword = password.trim();
    if (cleanUsername.length < 3) {
      throw ArgumentError('Username must be at least 3 characters.');
    }
    if (cleanPassword.length < 6) {
      throw ArgumentError('Password must be at least 6 characters.');
    }

    final normalizedRequestId = requestId.trim();
    if (normalizedRequestId.isEmpty || normalizedRequestId.length > 128) {
      throw ArgumentError('Setup request ID must contain 1 to 128 characters.');
    }

    final receiptRaw =
        LocalDatabaseService.getString(_setupReceiptKey(normalizedRequestId));
    if (receiptRaw != null && receiptRaw.isNotEmpty) {
      final receipt = jsonDecode(receiptRaw) as Map<String, dynamic>;
      final receiptName = (receipt['fullName'] ?? '').toString();
      final receiptUsername = (receipt['username'] ?? '').toString();
      final userId = (receipt['userId'] ?? '').toString();
      final user = await _findUserById(store, userId);
      if (receiptName != cleanName ||
          receiptUsername != cleanUsername ||
          user == null ||
          !user.isActive ||
          user.fullName != cleanName ||
          user.username.trim().toLowerCase() != cleanUsername ||
          !await PasswordHashing.verifyPassword(
            cleanPassword,
            user.passwordHash,
          )) {
        throw StateError(
          'Setup request ID was already used for another result.',
        );
      }
      if (store.security.activeUser?.id != user.id) {
        await store.security.applySessionUser(
          activeUser: user,
          currentRole: 'Admin',
          permissions: Set<String>.from(AppPermission.all),
          rememberLogin: true,
        );
      }
      return;
    }

    final existingUsers = <AppUser>[
      ...store.security.users,
      if (store.security.activeUser != null &&
          !store.security.users.any(
            (user) => user.id == store.security.activeUser!.id,
          ))
        store.security.activeUser!,
    ];
    final activeUsers = existingUsers.where((user) => user.isActive).toList();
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
    final onlyLegacyAdmin = activeUsers.length == 1 &&
        activeUsers.first.id == 'admin' &&
        activeUsers.first.username.trim().toLowerCase() == 'admin' &&
        await PasswordHashing.verifyPassword(
          legacyPassword,
          activeUsers.first.passwordHash,
        ) &&
        activeUsers.first.lastLoginAt == null;
    if (activeUsers.isNotEmpty && !onlyLegacyAdmin) {
      throw StateError('Initial administrator setup is already complete.');
    }

    final platform = store.runtime.identity.platform;
    if (platform == AppPlatformType.web) {
      throw StateError(
        'Web devices cannot create a Host. Use Connect to Store from Web.',
      );
    }
    final now = DateTime.now();
    final hostIdentity = store.runtime.identity.copyWith(
      deviceRole: DeviceRole.host,
      syncMode: store.runtime.identity.syncMode == SyncMode.directConnected ||
              store.runtime.identity.syncMode == SyncMode.marketplaceEnabled
          ? store.runtime.identity.syncMode
          : SyncMode.lanOnly,
      hostDeviceId: '',
      updatedAt: now,
    );
    final identityBeforeSetup = store.runtime.identity;
    final passwordHash = await PasswordHashing.hashPassword(cleanPassword);
    final adminUser = onlyLegacyAdmin
        ? activeUsers.first.copyWith(
            fullName: cleanName,
            username: cleanUsername,
            passwordHash: passwordHash,
            roleId: 'admin',
            isSystem: true,
            updatedAt: now,
            lastLoginAt: now,
          )
        : AppUser(
            id: 'admin_${now.microsecondsSinceEpoch}',
            fullName: cleanName,
            username: cleanUsername,
            passwordHash: passwordHash,
            roleId: 'admin',
            isSystem: true,
            createdAt: now,
            updatedAt: now,
            lastLoginAt: now,
          );
    try {
      await LocalDatabaseService.runSqliteAuthoritativeTransaction(() async {
        await store.runtime.updateIdentityDuringSetup(hostIdentity);

        final existingRoles = store.security.roles;
        if (existingRoles.indexWhere((role) => role.id == 'admin') == -1) {
          await LocalDatabaseService.replaceBusinessEntityJsonListImmediate(
            BusinessSqliteStore.rolesKey,
            <Map<String, dynamic>>[
              ...existingRoles
                  .where((role) => role.id != 'admin')
                  .map((item) => item.toJson()),
              UserRole(
                id: 'admin',
                name: 'Admin',
                permissions: Set<String>.from(AppPermission.all),
                isSystem: true,
              ).toJson(),
            ],
          );
        }

        final existingUsers = store.security.users;
        final users = <Map<String, dynamic>>[
          ...existingUsers
              .where((user) => user.id != adminUser.id)
              .map((item) => item.toJson()),
          adminUser.toJson(),
        ];
        await LocalDatabaseService.replaceBusinessEntityJsonListImmediate(
          BusinessSqliteStore.usersKey,
          users,
        );
        await LocalDatabaseService.setString(
          _setupReceiptKey(normalizedRequestId),
          jsonEncode(<String, String>{
            'fullName': cleanName,
            'username': cleanUsername,
            'userId': adminUser.id,
          }),
        );
        await _seedCatalogDefaultsIfMissing(store);
      });
    } catch (_) {
      // Identity and transport writes participate in the same SQLite
      // transaction as the admin role/user/catalog setup. Rehydrate the
      // scalar mirror after rollback, then restore the in-memory projection
      // without staging a new sync event.
      await LocalDatabaseService.refreshSqliteMirrorAfterRollback();
      await store.runtime.updateIdentityDuringSetup(identityBeforeSetup);
      rethrow;
    }
    await store.runtime.refreshAfterDatabaseChange(BusinessSqliteStore.usersKey);
    await store.security.applySessionUser(
      activeUser: adminUser,
      currentRole: 'Admin',
      permissions: Set<String>.from(AppPermission.all),
      rememberLogin: true,
    );
  }

  static Future<void> recoverOnlineStoreOwnerIdentity(
    ApplicationSession store, {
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
  }) async {
    final cleanStoreId = storeId.trim().toUpperCase();
    final cleanBranchId = branchId.trim().toUpperCase();
    final cleanUsername = username.trim().toLowerCase();
    final cleanPassword = password.trim();
    if (!RegExp(r'^ST-[A-Z0-9]{6,}$').hasMatch(cleanStoreId)) {
      throw ArgumentError('Online login did not return a valid Store ID.');
    }
    if (!RegExp(r'^BR-[A-Z0-9]{6,}$').hasMatch(cleanBranchId)) {
      throw ArgumentError('Online login did not return a valid Branch ID.');
    }
    if (cleanUsername.length < 3) {
      throw ArgumentError('Username must be at least 3 characters.');
    }
    if (cleanPassword.length < 6) {
      throw ArgumentError('Password must be at least 6 characters.');
    }

    final now = DateTime.now();
    final platform = store.runtime.identity.platform;
    if (platform == AppPlatformType.web) {
      throw StateError(
        'Web devices cannot recover a Host. Use a desktop device, then import the backup.',
      );
    }

    final role = deviceRole ?? DeviceRole.host;
    final recoveredIdentity = store.runtime.identity.copyWith(
      storeId: cleanStoreId,
      branchId: cleanBranchId,
      deviceRole: role,
      syncMode: syncMode ?? SyncMode.localOnly,
      activeSyncTransport: syncMode == SyncMode.directConnected ? 'direct' : '',
      hostDeviceId: hostDeviceId ??
          (role == DeviceRole.host
              ? store.sync.deviceId
              : store.runtime.identity.hostDeviceId),
      deviceToken: (deviceToken == null || deviceToken.trim().isEmpty)
          ? store.runtime.identity.deviceToken
          : deviceToken.trim(),
      controlPlaneTenantId:
          (controlPlaneTenantId == null || controlPlaneTenantId.trim().isEmpty)
              ? store.runtime.identity.controlPlaneTenantId
              : controlPlaneTenantId.trim(),
      deviceId: store.sync.deviceId,
      platform: platform,
      updatedAt: now,
    );
    await store.runtime.updateIdentityDuringSetup(recoveredIdentity);

    final cleanStoreName = storeName.trim();
    if (cleanStoreName.isNotEmpty) {
      await LocalDatabaseService.setString(
        'store_profile_v5',
        jsonEncode(
          store.runtime.profile.copyWith(name: cleanStoreName).toJson(),
        ),
      );
      await store.runtime.refreshAfterDatabaseChange('store_profile_v5');
    }

    final passwordHash = await PasswordHashing.hashPassword(cleanPassword);
    final existingAdminRole = store.security.roleById('admin');
    if (existingAdminRole == null) {
      await LocalDatabaseService.replaceBusinessEntityJsonListImmediate(
        BusinessSqliteStore.rolesKey,
        <Map<String, dynamic>>[
          UserRole(
            id: 'admin',
            name: 'Admin',
            permissions: Set<String>.from(AppPermission.all),
            isSystem: true,
          ).toJson(),
        ],
      );
      await store.runtime.refreshAfterDatabaseChange(BusinessSqliteStore.rolesKey);
    }
    AppUser? existingUser;
    for (final user in store.security.users) {
      if (user.username.trim().toLowerCase() == cleanUsername) {
        existingUser = user;
        break;
      }
    }
    final recoveredUser = existingUser == null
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
        : existingUser.copyWith(
            passwordHash: passwordHash,
            roleId: 'admin',
            updatedAt: now,
            lastLoginAt: now,
            isSystem: true,
          );
    final currentUsers = store.security.users.toList(growable: false);
    final updatedUsers = currentUsers
        .where((user) => user.id != recoveredUser.id)
        .map((user) => user.toJson())
        .toList(growable: false);
    await LocalDatabaseService.replaceBusinessEntityJsonListImmediate(
      BusinessSqliteStore.usersKey,
      <Map<String, dynamic>>[
        ...updatedUsers,
        recoveredUser.toJson(),
      ],
    );
    await store.runtime.refreshAfterDatabaseChange(BusinessSqliteStore.usersKey);
    await store.security.applySessionUser(
      activeUser: recoveredUser,
      currentRole: 'Admin',
      permissions: Set<String>.from(AppPermission.all),
      rememberLogin: true,
    );
  }

  static Future<void> applyStoreOwnerCredentials(
    ApplicationSession store, {
    required String username,
    required String password,
    String? fullName,
  }) async {
    final owner = store.security.activeUser;
    if (owner == null) return;
    final cleanPassword = password.trim();
    if (cleanPassword.length < 6) {
      throw ArgumentError(
          'Store Owner password must be at least 6 characters.');
    }
    final normalizedUsername = username.trim().toLowerCase().isEmpty
        ? owner.username.trim().toLowerCase()
        : username.trim().toLowerCase();
    final cleanName = (fullName ?? owner.fullName).trim().isEmpty
        ? owner.fullName
        : (fullName ?? owner.fullName).trim();
    final updated = owner.copyWith(
      username: normalizedUsername,
      fullName: cleanName,
      passwordHash: await PasswordHashing.hashPassword(cleanPassword),
      roleId: 'admin',
      extraPermissions: const <String>{},
      deniedPermissions: const <String>{},
      isActive: true,
      isSystem: true,
      updatedAt: DateTime.now(),
    );
    await LocalDatabaseService.replaceBusinessEntityJsonListImmediate(
      BusinessSqliteStore.usersKey,
      <Map<String, dynamic>>[
        ...store.security.users
            .where((user) => user.id != updated.id)
            .map((user) => user.toJson()),
        updated.toJson(),
      ],
    );
    await store.runtime.refreshAfterDatabaseChange(BusinessSqliteStore.usersKey);
    await store.security.applySessionUser(
      activeUser: updated,
      currentRole: 'Admin',
      permissions: Set<String>.from(AppPermission.all),
      rememberLogin: store.security.rememberLogin,
    );
  }

  static Future<void> _seedCatalogDefaultsIfMissing(ApplicationSession store) async {
    if (((await ProductRepository.getCategories()) ?? const <String>[])
        .isEmpty) {
      await LocalDatabaseService.replaceBusinessEntityJsonListImmediate(
        BusinessSqliteStore.categoriesKey,
        <Map<String, dynamic>>[
          CatalogItem(
            id: 'category_default',
            nameEn: 'General',
            nameAr: '',
            code: 'GENERAL',
            createdAt: DateTime.now(),
            updatedAt: DateTime.now(),
          ).toJson(),
        ],
      );
    }
    final brands = await InventoryRepository.getCatalogItems(
      BusinessSqliteStore.brandsKey,
    );
    if ((brands ?? const <CatalogItem>[]).isEmpty) {
      await LocalDatabaseService.replaceBusinessEntityJsonListImmediate(
        BusinessSqliteStore.brandsKey,
        <Map<String, dynamic>>[
          CatalogItem(
            id: 'brand_default',
            nameEn: 'Default Brand',
            nameAr: '',
            code: 'DEFAULT',
            createdAt: DateTime.now(),
            updatedAt: DateTime.now(),
          ).toJson(),
        ],
      );
    }
    final units = await InventoryRepository.getCatalogItems(
      BusinessSqliteStore.unitsKey,
    );
    if ((units ?? const <CatalogItem>[]).isEmpty) {
      await LocalDatabaseService.replaceBusinessEntityJsonListImmediate(
        BusinessSqliteStore.unitsKey,
        <Map<String, dynamic>>[
          CatalogItem(
            id: 'unit_default',
            nameEn: 'Piece',
            nameAr: '',
            code: 'PCS',
            createdAt: DateTime.now(),
            updatedAt: DateTime.now(),
          ).toJson(),
        ],
      );
    }
  }
}
