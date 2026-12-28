import 'dart:convert';

import 'package:ventio/core/contracts/application_session.dart';
import '../../models/app_identity.dart';
import '../../models/app_user.dart';
import '../../models/catalog_item.dart';
import '../../models/user_role.dart';
import '../repositories/business_repositories.dart';
import '../services/local_database_service.dart';
import '../services/password_hashing.dart';
import '../storage/sqlite/business_sqlite_store.dart';

class StoreBootstrapService {
  StoreBootstrapService._();

  static Future<void> completeInitialAdminSetup(
    ApplicationSession store, {
    required String fullName,
    required String username,
    required String password,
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

    final existingUsers = store.security.users;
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

    final previousIdentity = store.runtime.identity;
    final platform = previousIdentity.platform;
    if (platform == AppPlatformType.web) {
      throw StateError(
        'Web devices cannot create a Host. Use Connect to Store from Web.',
      );
    }
    final now = DateTime.now();
    final hostIdentity = previousIdentity.copyWith(
      deviceRole: DeviceRole.host,
      syncMode: previousIdentity.syncMode == SyncMode.directConnected ||
              previousIdentity.syncMode == SyncMode.marketplaceEnabled
          ? previousIdentity.syncMode
          : SyncMode.lanOnly,
      hostDeviceId: '',
      updatedAt: now,
    );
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
        // Keep host promotion in the same authoritative transaction as the
        // administrator and role records. A failed write must not leave a
        // device marked as a Host without a completed local administrator.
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
        await _seedCatalogDefaultsIfMissing(store);
      });
    } catch (error, stackTrace) {
      // updateIdentityDuringSetup updates its in-memory value before its
      // persistence Future completes. Restore it as well as the rolled back
      // SQLite value before rethrowing the original setup failure.
      try {
        await store.runtime.updateIdentityDuringSetup(previousIdentity);
      } catch (_) {
        // The update assigns the visible identity before persistence. On a
        // failed restore, SQLite still contains the transaction's preimage.
      }
      Error.throwWithStackTrace(error, stackTrace);
    }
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
    final cleanStoreName = storeName.trim();
    final passwordHash = await PasswordHashing.hashPassword(cleanPassword);
    final existingAdminRole = store.security.roleById('admin');
    final previousIdentity = store.runtime.identity;
    final recoveredProfile = cleanStoreName.isEmpty
        ? null
        : store.runtime.profile.copyWith(name: cleanStoreName);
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
    try {
      await LocalDatabaseService.runSqliteAuthoritativeTransaction(() async {
        // Identity, profile, role, and local owner must move together. Keep
        // runtime rehydration and session publication until after commit.
        await store.runtime.updateIdentityDuringSetup(recoveredIdentity);
        if (recoveredProfile != null) {
          await LocalDatabaseService.setString(
            'store_profile_v5',
            jsonEncode(recoveredProfile.toJson()),
          );
        }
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
        }
        await LocalDatabaseService.replaceBusinessEntityJsonListImmediate(
          BusinessSqliteStore.usersKey,
          <Map<String, dynamic>>[
            ...updatedUsers,
            recoveredUser.toJson(),
          ],
        );
      });
    } catch (error, stackTrace) {
      try {
        await LocalDatabaseService.refreshSqliteMirrorAfterRollback();
      } catch (_) {
        // Keep the original local recovery error for the caller.
      }
      try {
        await store.runtime.updateIdentityDuringSetup(previousIdentity);
      } catch (_) {
        // updateIdentityDuringSetup sets the visible value before persistence;
        // SQLite transaction rollback retains the durable identity preimage.
      }
      Error.throwWithStackTrace(error, stackTrace);
    }
    if (recoveredProfile != null) {
      await store.runtime.refreshAfterDatabaseChange('store_profile_v5');
    }
    if (existingAdminRole == null) {
      await store.runtime.refreshAfterDatabaseChange(BusinessSqliteStore.rolesKey);
    }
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
