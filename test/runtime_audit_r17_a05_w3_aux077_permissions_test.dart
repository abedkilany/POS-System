import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/features/settings/settings_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

const _directCodeKey = 'direct_pairing_code_v1';
const _directExpiryKey = 'direct_pairing_expires_at_v1';
const _directCode = 'R17W3VIEWONLYCODE';

Future<List<Map<String, Object?>>> _settingRows(M03Fixture fixture) async {
  final rows = await fixture.database.customSelect(
    'SELECT key, value FROM settings WHERE key IN (?, ?) ORDER BY key',
    variables: const <Variable<Object>>[
      Variable<String>(_directCodeKey),
      Variable<String>(_directExpiryKey),
    ],
  ).get();
  return rows.map((row) => row.data).toList(growable: false);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'R17-A05-W3-08 AUX-077 sync-view actor can reveal persisted Direct pairing code',
    (tester) async {
      m03UseWideView(tester);
      final fixture = await m03OpenWidgetFixture(tester);
      addTearDown(fixture.close);
      const permissions = <String>{
        AppPermission.settingsView,
        AppPermission.syncView,
      };
      await fixture.store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'r17-a05-w3-view-only',
          fullName: 'R17 A05 W3 view-only',
          username: 'r17-a05-w3-view-only',
          passwordHash: '',
          roleId: 'r17-a05-w3-view-only',
          extraPermissions: permissions,
        ),
        currentRole: 'r17-a05-w3-view-only',
        permissions: permissions,
        rememberLogin: false,
      );

      final expiresAt = DateTime.now().add(const Duration(hours: 1));
      await LocalDatabaseService.setString(_directCodeKey, _directCode);
      await LocalDatabaseService.setString(
        _directExpiryKey,
        expiresAt.toIso8601String(),
      );
      await LocalDatabaseService.flushPendingWrites();
      final before = await _settingRows(fixture);
      expect(before, hasLength(2));
      final mirrorBefore = await fixture.database.customSelect(
        'SELECT key, value FROM local_key_values WHERE key IN (?, ?) ORDER BY key',
        variables: const <Variable<Object>>[
          Variable<String>(_directCodeKey),
          Variable<String>(_directExpiryKey),
        ],
      ).get();
      expect(mirrorBefore, hasLength(2));

      await tester.pumpWidget(
        m03App(
          SettingsPage(
            store: fixture.store,
            themeMode: ThemeMode.light,
            onLocaleChanged: (_) {},
            onThemeModeChanged: (_) {},
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(SettingsPage)));
      await tester.tap(find.text(tr.text('sync')).first);
      await tester.pump(const Duration(milliseconds: 100));

      expect(fixture.store.security.hasPermission(AppPermission.syncView), isTrue);
      expect(fixture.store.security.hasPermission(AppPermission.syncManage), isFalse);
      final showCode = find.text(tr.text('show_code'));
      expect(showCode, findsOneWidget);
      await tester.tap(showCode);
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text(_directCode), findsOneWidget);

      // The restricted actor reveals the stored one-time secret through the
      // actual Settings Sync route. Showing it is read-only: both durable rows
      // and their in-memory values remain byte-for-byte unchanged.
      expect(LocalDatabaseService.getString(_directCodeKey), _directCode);
      expect(
        LocalDatabaseService.getString(_directExpiryKey),
        expiresAt.toIso8601String(),
      );
      await LocalDatabaseService.flushPendingWrites();
      expect(await _settingRows(fixture), equals(before));
      final compatibilityRows = await fixture.database.customSelect(
        'SELECT key, value FROM local_key_values WHERE key IN (?, ?) ORDER BY key',
        variables: const <Variable<Object>>[
          Variable<String>(_directCodeKey),
          Variable<String>(_directExpiryKey),
        ],
      ).get();
      expect(compatibilityRows, hasLength(2));
      expect(
        compatibilityRows.map((row) => row.data).toList(growable: false),
        equals(mirrorBefore.map((row) => row.data).toList(growable: false)),
      );
    },
  );
}
