import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/google_drive_backup_service.dart';
import 'package:ventio/core/services/local_auto_backup_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/features/assistant/assistant_chat_history_store.dart';
import 'package:ventio/features/maintenance/diagnostics_page.dart';
import 'package:ventio/features/settings/settings_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

Future<void> _actor(M03Fixture fixture, Set<String> permissions) =>
    fixture.store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'm03-batch10-actor',
        fullName: 'M03 test actor',
        username: 'm03-batch10-actor',
        passwordHash: '',
        roleId: 'm03-batch10-role',
      ),
      currentRole: 'm03-batch10-role',
      permissions: permissions,
      rememberLogin: false,
    );

Future<Map<String, Object?>> _chatRows(M03Fixture fixture) async => {
  'conversations': (await fixture.database.customSelect(
    'SELECT * FROM assistant_conversations ORDER BY id',
  ).get()).map((row) => row.data).toList(),
  'turns': (await fixture.database.customSelect(
    'SELECT * FROM assistant_chat_turns ORDER BY id',
  ).get()).map((row) => row.data).toList(),
};

Future<void> _chatFault(M03Fixture fixture, String table, String operation,
    Future<void> Function() action) async {
  final before = await _chatRows(fixture);
  final history = AssistantChatHistoryStore();
  final beforeList = (await history.listConversations(fixture.store))
      .map((row) => (row.id, row.title, row.updatedAt, row.turnCount)).toList();
  await fixture.database.customStatement("""
    CREATE TEMP TRIGGER m03_chat_atomic_fault BEFORE $operation ON $table
    BEGIN SELECT RAISE(ABORT, 'm03 chat atomic fault'); END
  """);
  try {
    await expectLater(action(), throwsA(predicate<Object>(
      (error) => error.toString().contains('m03 chat atomic fault'),
    )));
    expect(await _chatRows(fixture), equals(before));
    expect((await history.listConversations(fixture.store))
        .map((row) => (row.id, row.title, row.updatedAt, row.turnCount)).toList(),
        equals(beforeList));
  } finally {
    await fixture.database.customStatement('DROP TRIGGER m03_chat_atomic_fault');
  }
}

Future<Map<String, Object?>> _scalarRows(M03Fixture fixture,
    List<String> keys) async {
  final result = <String, Object?>{};
  for (final key in keys) {
    result['cache:$key'] = LocalDatabaseService.getString(key);
    for (final table in ['settings', 'local_key_values']) {
      result['$table:$key'] = (await fixture.database.customSelect(
        'SELECT key, value, updated_at FROM $table WHERE key = ?',
        variables: <Variable<Object>>[Variable<String>(key)],
      ).get()).map((row) => row.data).toList();
    }
  }
  return result;
}

class _CredentialPicker extends FilePicker {
  _CredentialPicker(this.result);
  final FilePickerResult result;
  int requests = 0;
  Completer<FilePickerResult?>? delayed;

  @override
  Future<FilePickerResult?> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    bool allowCompression = true,
    int compressionQuality = 30,
    bool allowMultiple = false,
    bool withData = false,
    bool withReadStream = false,
    bool lockParentWindow = false,
    bool readSequential = false,
  }) async {
    requests++;
    final pending = delayed;
    return pending == null ? result : await pending.future;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('AUD-T01C-ARCH-M03-AUX045-NEW-CONVERSATION-ATOMIC', () async {
    final fixture = await M03Fixture.open();
    final history = AssistantChatHistoryStore();
    Future<void> begin() async {
      await history.beginExchange(fixture.store, userContent: 'New question');
    }
    await _chatFault(fixture, 'assistant_chat_turns', 'INSERT', begin);
    await _chatFault(fixture, 'assistant_conversations', 'UPDATE', begin);
    final pending = await history.beginExchange(fixture.store, userContent: 'New question');
    final listed = await history.listConversations(fixture.store);
    expect(listed.single.id, pending.conversationId);
    expect(listed.single.turnCount, 1);
    final turns = await fixture.database.customSelect(
      'SELECT id, assistant_status FROM assistant_chat_turns WHERE conversation_id = ?',
      variables: <Variable<Object>>[Variable<String>(pending.conversationId)],
    ).get();
    expect(turns.single.data, {'id': pending.exchangeId, 'assistant_status': 'pending'});
  });

  test('AUD-T01C-ARCH-M03-AUX006-EXISTING-CONVERSATION-ATOMIC', () async {
    final fixture = await M03Fixture.open();
    final history = AssistantChatHistoryStore();
    await _chatFault(fixture, 'assistant_chat_turns', 'INSERT', () async {
      await history.beginExchange(fixture.store, userContent: 'First question');
    });
    final first = await history.beginExchange(fixture.store, userContent: 'First question');
    await history.completeExchange(fixture.store, exchangeId: first.exchangeId,
        assistantContent: 'First answer', reports: const []);
    Future<void> append() async {
      await history.beginExchange(fixture.store,
          conversationId: first.conversationId, userContent: 'Follow-up');
    }
    await _chatFault(fixture, 'assistant_chat_turns', 'INSERT', append);
    await _chatFault(fixture, 'assistant_conversations', 'UPDATE', append);
    await append();
    final listed = await history.listConversations(fixture.store);
    expect(listed.single.id, first.conversationId);
    expect(listed.single.turnCount, 2);
    final turns = await fixture.database.customSelect(
      'SELECT user_content, assistant_status FROM assistant_chat_turns WHERE conversation_id = ? ORDER BY rowid',
      variables: <Variable<Object>>[Variable<String>(first.conversationId)],
    ).get();
    expect(turns.map((row) => row.data).toList(), [
      {'user_content': 'First question', 'assistant_status': 'complete'},
      {'user_content': 'Follow-up', 'assistant_status': 'pending'},
    ]);
  });

  test('AUD-T01C-ARCH-M03-SYS038-SCALAR-MIRROR-ATOMIC', () async {
    final fixture = await M03Fixture.open();
    const key = 'm03_raw_atomic_fixture_v1';
    await LocalDatabaseService.setString(key, '{"before":true}');
    final before = await _scalarRows(fixture, [key]);
    await fixture.database.customStatement("""
      CREATE TEMP TRIGGER m03_raw_mirror_fault BEFORE INSERT ON local_key_values
      WHEN NEW.key = '$key'
      BEGIN SELECT RAISE(ABORT, 'm03 raw mirror fault'); END
    """);
    try {
      await expectLater(LocalDatabaseService.setString(key, '{"after":true}'),
        throwsA(predicate<Object>((error) => error.toString().contains('m03 raw mirror fault'))));
      expect(await _scalarRows(fixture, [key]), before);
    } finally {
      await fixture.database.customStatement('DROP TRIGGER m03_raw_mirror_fault');
    }
    await LocalDatabaseService.setString(key, '{"after":true}');
    expect(LocalDatabaseService.getString(key), '{"after":true}');
    for (final table in ['settings', 'local_key_values']) {
      final row = await fixture.database.customSelect(
        'SELECT value FROM $table WHERE key = ?', variables: <Variable<Object>>[Variable<String>(key)],
      ).getSingle();
      expect(row.read<String>('value'), '{"after":true}');
    }
  });

  test('AUD-T01C-ARCH-M03-SYS027-BACKUP-SETTINGS-ATOMIC', () async {
    final fixture = await M03Fixture.open();
    const keys = [
      'local_auto_backup_enabled_v1', 'local_auto_backup_location_v1',
      'local_auto_backup_daily_count_v1', 'local_auto_backup_weekly_count_v1',
      'local_auto_backup_monthly_count_v1',
    ];
    const old = LocalAutoBackupSettings(enabled: false, locationPath: '/fixture/before',
      dailyCount: 5, weeklyCount: 3, monthlyCount: 2);
    const next = LocalAutoBackupSettings(enabled: true, locationPath: '/fixture/after',
      dailyCount: 9, weeklyCount: 6, monthlyCount: 8);
    await LocalAutoBackupService.saveSettings(old);
    final before = await _scalarRows(fixture, keys);
    for (final table in ['settings', 'local_key_values']) {
      await fixture.database.customStatement("""
        CREATE TEMP TRIGGER m03_backup_settings_fault BEFORE INSERT ON $table
        WHEN NEW.key = 'local_auto_backup_monthly_count_v1'
        BEGIN SELECT RAISE(ABORT, 'm03 backup settings fault'); END
      """);
      try {
        await expectLater(LocalAutoBackupService.saveSettings(next),
          throwsA(predicate<Object>((error) => error.toString().contains('m03 backup settings fault'))));
        expect(await _scalarRows(fixture, keys), before);
        final restored = await LocalAutoBackupService.loadSettings();
        expect((restored.enabled, restored.locationPath, restored.dailyCount,
          restored.weeklyCount, restored.monthlyCount), (false, '/fixture/before', 5, 3, 2));
      } finally {
        await fixture.database.customStatement('DROP TRIGGER m03_backup_settings_fault');
      }
    }
    await LocalAutoBackupService.saveSettings(next);
    final saved = await LocalAutoBackupService.loadSettings();
    expect((saved.enabled, saved.locationPath, saved.dailyCount, saved.weeklyCount, saved.monthlyCount),
      (true, '/fixture/after', 9, 6, 8));
    for (final (index, key) in keys.indexed) {
      for (final table in ['settings', 'local_key_values']) {
        final row = await fixture.database.customSelect('SELECT value FROM $table WHERE key = ?',
          variables: <Variable<Object>>[Variable<String>(key)]).getSingle();
        expect(row.read<String>('value'), ['true', '/fixture/after', '9', '6', '8'][index]);
      }
    }
  });

  testWidgets('AUD-T01C-ARCH-M03-AUX040-CLEANUP-PERMISSION', (tester) async {
    m03UseWideView(tester);
    final fixture = await m03OpenWidgetFixture(tester);
    const id = 'm03-batch10-old-log';
    await fixture.database.customStatement(
      'INSERT INTO app_logs (id, created_at, level, area, action, message, is_important) VALUES (?, ?, ?, ?, ?, ?, 0)',
      <Object?>[id, DateTime.now().toUtc().subtract(const Duration(days: 20)).toIso8601String(),
        'warning', 'maintenance', 'permission_probe', 'Old eligible log'],
    );
    Future<int> remaining() async => (await fixture.database.customSelect(
      'SELECT COUNT(*) AS count FROM app_logs WHERE id = ?',
      variables: <Variable<Object>>[const Variable<String>(id)],
    ).getSingle()).read<int>('count');

    await _actor(fixture, {AppPermission.maintenanceView, AppPermission.maintenanceManage});
    await tester.pumpWidget(m03App(Scaffold(body: DiagnosticsPage(store: fixture.store))));
    await tester.pumpAndSettle();
    final tr = AppLocalizations.of(tester.element(find.byType(DiagnosticsPage)));
    final cleanup = find.widgetWithText(OutlinedButton, tr.text('delete_old_non_important_logs'));
    final clear = find.widgetWithText(OutlinedButton, tr.text('clear_all_technical_logs'));
    final staleCleanup = tester.widget<OutlinedButton>(cleanup).onPressed!;
    final staleClear = tester.widget<OutlinedButton>(clear).onPressed!;
    await _actor(fixture, {AppPermission.maintenanceView});
    staleCleanup();
    staleClear();
    await tester.pumpAndSettle();
    expect(await remaining(), 1);
    await tester.pumpWidget(m03App(Scaffold(body: DiagnosticsPage(key: const ValueKey('view'), store: fixture.store))));
    await tester.pumpAndSettle();
    expect(tester.widget<OutlinedButton>(cleanup).onPressed, isNull);
    expect(tester.widget<OutlinedButton>(clear).onPressed, isNull);
    expect(await remaining(), 1);
    await _actor(fixture, {AppPermission.maintenanceView, AppPermission.maintenanceManage});
    await tester.pumpWidget(m03App(Scaffold(body: DiagnosticsPage(key: const ValueKey('manage'), store: fixture.store))));
    await tester.pumpAndSettle();
    await tester.ensureVisible(cleanup);
    await tester.tap(cleanup);
    await tester.pumpAndSettle();
    expect(await remaining(), 0);
  });

  testWidgets('AUD-T01C-ARCH-M03-SYS041-CREDENTIAL-IMPORT-PERMISSION', (tester) async {
    m03UseWideView(tester);
    final fixture = await m03OpenWidgetFixture(tester);
    const json = '{"installed":{"client_id":"m03-fixture-client","client_secret":"m03-fixture-secret"}}';
    final bytes = Uint8List.fromList(utf8.encode(json));
    final picker = _CredentialPicker(FilePickerResult([
      PlatformFile(name: 'fixture.json', size: bytes.length, bytes: bytes),
    ]));
    m03UsePicker(picker);
    final before = await GoogleDriveBackupService.loadSettings();
    Future<void> open(String key) async {
      await tester.pumpWidget(m03App(SettingsPage(key: ValueKey(key),
        onLocaleChanged: (_) {}, onThemeModeChanged: (_) {},
        themeMode: ThemeMode.light, store: fixture.store)));
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(tester.element(find.byType(SettingsPage)));
      await tester.tap(find.text(tr.text('settings_backups')));
      await tester.pumpAndSettle();
      final header = find.text(tr.text('google_drive_backup'));
      await tester.ensureVisible(header);
      await tester.tap(header);
      await tester.pumpAndSettle();
      for (var i = 0; i < 5; i++) {
        await tester.longPress(header);
        await tester.pumpAndSettle();
      }
    }
    await _actor(fixture, {AppPermission.backupExport});
    await open('export');
    final tr = AppLocalizations.of(tester.element(find.byType(SettingsPage)));
    final button = find.widgetWithText(OutlinedButton, tr.text('import_google_credentials_file'));
    expect(button, findsNothing);
    expect(picker.requests, 0);
    await _actor(fixture, {AppPermission.backupExport, AppPermission.backupManage});
    await open('manage');
    expect(button, findsOneWidget);
    picker.delayed = Completer<FilePickerResult?>();
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pump();
    expect(picker.requests, 1);
    await _actor(fixture, {AppPermission.backupExport});
    picker.delayed!.complete(picker.result);
    await tester.pumpAndSettle();
    final denied = await GoogleDriveBackupService.loadSettings();
    expect((denied.clientId, denied.clientSecret), (before.clientId, before.clientSecret));
    picker.delayed = null;
    await _actor(fixture, {AppPermission.backupExport, AppPermission.backupManage});
    await open('manage-again');
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pumpAndSettle();
    final allowed = await GoogleDriveBackupService.loadSettings();
    expect((allowed.clientId, allowed.clientSecret), ('m03-fixture-client', 'm03-fixture-secret'));
    expect(picker.requests, 2);
  });
}
