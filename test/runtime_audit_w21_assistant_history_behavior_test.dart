import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/assistant/assistant_chat_history_store.dart';
import 'package:ventio/features/assistant/assistant_provider.dart';
import 'package:ventio/features/assistant/assistant_provider_settings_service.dart';

const MethodChannel _secureStorageChannel =
    MethodChannel('plugins.it_nomads.com/flutter_secure_storage');

class _SqlitePreferencesStore extends SharedPreferencesStorePlatform {
  _SqlitePreferencesStore(this._database);

  final VentioDriftDatabase _database;
  static const String _table = 'w21_shared_preferences_fixture';

  static Future<_SqlitePreferencesStore> attach(
    VentioDriftDatabase database,
  ) async {
    await database.customStatement('''
      CREATE TABLE IF NOT EXISTS $_table (
        key TEXT PRIMARY KEY NOT NULL,
        value_json TEXT NOT NULL
      )
    ''');
    return _SqlitePreferencesStore(database);
  }

  @override
  Future<Map<String, Object>> getAll() => getAllWithParameters(
        GetAllParameters(
          filter: PreferencesFilter(prefix: 'flutter.'),
        ),
      );

  @override
  Future<Map<String, Object>> getAllWithParameters(
    GetAllParameters parameters,
  ) async {
    final rows = await _database.customSelect(
      'SELECT key, value_json FROM $_table',
    ).get();
    final filter = parameters.filter;
    final values = <String, Object>{};
    for (final row in rows) {
      final key = row.read<String>('key');
      if (!key.startsWith(filter.prefix) ||
          (filter.allowList != null && !filter.allowList!.contains(key))) {
        continue;
      }
      values[key] = jsonDecode(row.read<String>('value_json')) as Object;
    }
    return values;
  }

  @override
  Future<bool> setValue(String valueType, String key, Object value) async {
    await _database.customStatement(
      'INSERT OR REPLACE INTO $_table (key, value_json) VALUES (?, ?)',
      variables: <Variable<Object>>[
        Variable<String>(key),
        Variable<String>(jsonEncode(value)),
      ],
    );
    return true;
  }

  @override
  Future<bool> remove(String key) async {
    await _database.customStatement(
      'DELETE FROM $_table WHERE key = ?',
      variables: <Variable<Object>>[Variable<String>(key)],
    );
    return true;
  }

  @override
  Future<bool> clear() => clearWithParameters(
        ClearParameters(filter: PreferencesFilter(prefix: 'flutter.')),
      );

  @override
  Future<bool> clearWithParameters(ClearParameters parameters) async {
    final filter = parameters.filter;
    final rows = await _database.customSelect(
      'SELECT key FROM $_table',
    ).get();
    for (final row in rows) {
      final key = row.read<String>('key');
      if (key.startsWith(filter.prefix) &&
          (filter.allowList == null || filter.allowList!.contains(key))) {
        await remove(key);
      }
    }
    return true;
  }
}

Map<String, String> _identitySeed({
  String storeId = 'ST-W21-ISOLATED',
  String deviceId = 'DV-W21-ISOLATED',
}) {
  final now = DateTime.utc(2026, 1, 1).toIso8601String();
  return <String, String>{
    'app_identity_v1': jsonEncode(<String, Object?>{
      'storeId': storeId,
      'branchId': 'BR-W21-ISOLATED',
      'deviceId': deviceId,
      'deviceName': 'W21 Test Host',
      'platform': 'windows',
      'deviceRole': 'host',
      'appRole': 'store',
      'syncMode': 'localOnly',
      'createdAt': now,
      'updatedAt': now,
      'hostDeviceId': '',
      'controlPlaneTenantId': '',
      'deviceToken': 'w21-test-device',
      'storeEpoch': 1,
      'recoveryKey': 'RK-W21-ISOLATED',
      'activeSyncTransport': 'local',
    }),
  };
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('assistant conversation persistence', () {
    late AppStore store;
    late VentioDriftDatabase db;
    late AssistantChatHistoryStore history;
    late Directory directory;
    late Map<String, String> secureValues;

    setUp(() async {
      SharedPreferences.setMockInitialValues(const <String, Object>{});
      secureValues = <String, String>{};
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(_secureStorageChannel, (call) async {
        final args = call.arguments as Map? ?? const <Object?, Object?>{};
        final key = args['key']?.toString() ?? '';
        switch (call.method) {
          case 'read':
            return secureValues[key];
          case 'readAll':
            return secureValues;
          case 'write':
            secureValues[key] = args['value']?.toString() ?? '';
            return null;
          case 'delete':
            secureValues.remove(key);
            return null;
          case 'containsKey':
            return secureValues.containsKey(key);
          case 'deleteAll':
            secureValues.clear();
            return null;
          default:
            return null;
        }
      });
      LocalDatabaseService.clearInMemoryStoreForTesting();
      LocalDatabaseService.useInMemoryStoreForTesting(_identitySeed());
      directory = await Directory.systemTemp.createTemp('t01c_w21_history_');
      db = VentioDriftDatabase(NativeDatabase(File('${directory.path}/chat.sqlite')));
      await db.initializeFoundation();
      SqliteMigrationManager.useDatabaseForTesting(db);
      SharedPreferencesStorePlatform.instance =
          await _SqlitePreferencesStore.attach(db);

      store = AppStore();
      await store.runtime.initialize();
      await store.security.completeInitialAdminSetup(
        fullName: 'W21 Administrator',
        username: 'w21-admin',
        password: 'W21TestPass123',
      );
      expect(await store.security.login('w21-admin', 'W21TestPass123'), isTrue);
      history = AssistantChatHistoryStore();
    });

    tearDown(() async {
      store.dispose();
      await LocalDatabaseService.resetForTesting();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(_secureStorageChannel, null);
      await directory.delete(recursive: true);
    });

    test('starts, completes, and reopens one conversation from SQLite after restart',
        () async {
      final pending = await history.beginExchange(
        store,
        userContent: 'Summarize the isolated test fixture.',
        attachmentName: 'summary.txt',
      );
      await history.completeExchange(
        store,
        exchangeId: pending.exchangeId,
        assistantContent: 'Two fixture rows were found.',
        reports: const <AssistantJsonMap>[
          <String, Object?>{'tool': 'sales_summary', 'period': 'today', 'total': 42},
        ],
      );

      final listed = await history.listConversations(store);
      expect(listed, hasLength(1));
      expect(listed.single.id, pending.conversationId);
      expect(listed.single.title, 'Summarize the isolated test fixture.');
      expect(listed.single.turnCount, 1);

      await SqliteMigrationManager.shutdown(maxAttempts: 1);
      db = VentioDriftDatabase(NativeDatabase(File('${directory.path}/chat.sqlite')));
      await db.initializeFoundation();
      SqliteMigrationManager.useDatabaseForTesting(db);

      final reopened = await history.loadConversation(
        store,
        conversationId: pending.conversationId,
      );
      expect(reopened, hasLength(1));
      expect(reopened.single.id, pending.exchangeId);
      expect(reopened.single.userContent, 'Summarize the isolated test fixture.');
      expect(reopened.single.assistantContent, 'Two fixture rows were found.');
      expect(reopened.single.assistantStatus, 'complete');
      expect(reopened.single.attachmentName, 'summary.txt');
      expect(reopened.single.reports, <AssistantJsonMap>[
        <String, Object?>{'tool': 'sales_summary', 'period': 'today', 'total': 42},
      ]);
    });

    test('failed exchange retry reuses its row and preserves the original question',
        () async {
      final pending = await history.beginExchange(
        store,
        userContent: 'Retry this isolated question.',
      );
      await history.failExchange(
        store,
        exchangeId: pending.exchangeId,
        friendlyMessage: 'Provider temporarily unavailable.',
      );

      final failed = await history.loadConversation(
        store,
        conversationId: pending.conversationId,
      );
      expect(failed, hasLength(1));
      expect(failed.single.assistantStatus, 'failed');
      expect(failed.single.userContent, 'Retry this isolated question.');

      await SqliteMigrationManager.shutdown(maxAttempts: 1);
      db = VentioDriftDatabase(
        NativeDatabase(File('${directory.path}/chat.sqlite')),
      );
      await db.initializeFoundation();
      SqliteMigrationManager.useDatabaseForTesting(db);
      final invalidRetry = await history.retryExchange(
        store,
        exchangeId: 'missing-assistant-exchange',
      );
      expect(invalidRetry, isNull);
      final failedAfterReopen = await history.loadConversation(
        store,
        conversationId: pending.conversationId,
      );
      expect(failedAfterReopen, hasLength(1));
      expect(failedAfterReopen.single.assistantStatus, 'failed');

      final retry = await history.retryExchange(
        store,
        exchangeId: pending.exchangeId,
      );
      expect(retry?.exchangeId, pending.exchangeId);
      await history.completeExchange(
        store,
        exchangeId: pending.exchangeId,
        assistantContent: 'Recovered answer.',
        reports: const <AssistantJsonMap>[],
      );

      final completed = await history.loadConversation(
        store,
        conversationId: pending.conversationId,
      );
      expect(completed, hasLength(1));
      expect(completed.single.id, pending.exchangeId);
      expect(completed.single.userContent, 'Retry this isolated question.');
      expect(completed.single.assistantContent, 'Recovered answer.');
      expect(completed.single.assistantStatus, 'complete');
    });

    test('failed assistant retry survives a fresh app and history service after reopen',
        () async {
      final pending = await history.beginExchange(
        store,
        userContent: 'Restart-safe assistant retry fixture.',
      );
      await history.failExchange(
        store,
        exchangeId: pending.exchangeId,
        friendlyMessage: 'Provider temporarily unavailable.',
      );

      final previousStore = store;
      await previousStore.runtime.prepareForShutdown();
      previousStore.dispose();
      await SqliteMigrationManager.shutdown(maxAttempts: 1);
      db = VentioDriftDatabase(
        NativeDatabase(File('${directory.path}/chat.sqlite')),
      );
      await db.initializeFoundation();
      SqliteMigrationManager.useDatabaseForTesting(db);

      store = AppStore();
      await store.runtime.initialize();
      expect(await store.security.login('w21-admin', 'W21TestPass123'), isTrue);
      history = AssistantChatHistoryStore();

      final restored = await history.loadConversation(
        store,
        conversationId: pending.conversationId,
      );
      expect(restored, hasLength(1));
      expect(restored.single.id, pending.exchangeId);
      expect(restored.single.userContent, 'Restart-safe assistant retry fixture.');
      expect(restored.single.assistantStatus, 'failed');

      final retry = await history.retryExchange(
        store,
        exchangeId: pending.exchangeId,
      );
      expect(retry?.exchangeId, pending.exchangeId);
      await history.completeExchange(
        store,
        exchangeId: pending.exchangeId,
        assistantContent: 'Recovered after restart.',
        reports: const <AssistantJsonMap>[],
      );

      final completed = await history.loadConversation(
        store,
        conversationId: pending.conversationId,
      );
      expect(completed, hasLength(1));
      expect(completed.single.id, pending.exchangeId);
      expect(completed.single.userContent, 'Restart-safe assistant retry fixture.');
      expect(completed.single.assistantContent, 'Recovered after restart.');
      expect(completed.single.assistantStatus, 'complete');
    });

    test('concurrent retries target the same persisted exchange row', () async {
      final pending = await history.beginExchange(
        store,
        userContent: 'One exchange retried concurrently.',
      );
      await history.failExchange(
        store,
        exchangeId: pending.exchangeId,
        friendlyMessage: 'Temporary provider failure.',
      );

      final retries = await Future.wait<AssistantPendingExchange?>([
        history.retryExchange(store, exchangeId: pending.exchangeId),
        history.retryExchange(store, exchangeId: pending.exchangeId),
      ]);
      expect(retries.map((retry) => retry?.exchangeId).toSet(),
          <String>{pending.exchangeId});
      final row = await db.customSelect(
        'SELECT COUNT(*) AS turnCount, user_content AS userContent, '
        'assistant_status AS status FROM assistant_chat_turns WHERE id = ?',
        variables: <Variable<Object>>[
          Variable<String>(pending.exchangeId),
        ],
      ).getSingle();
      expect(row.data['turnCount'], 1);
      expect(row.data['userContent'], 'One exchange retried concurrently.');
      expect(row.data['status'], 'pending');
    });

    test('retry restores failed exchange state when conversation touch fails',
        () async {
      final pending = await history.beginExchange(
        store,
        userContent: 'Keep failure state if retry persistence is interrupted.',
      );
      await history.failExchange(
        store,
        exchangeId: pending.exchangeId,
        friendlyMessage: 'Original failure state.',
      );
      await db.customStatement('''
        CREATE TRIGGER fail_assistant_conversation_touch
        BEFORE UPDATE ON assistant_conversations
        BEGIN
          SELECT RAISE(ABORT, 'injected conversation-touch failure');
        END
      ''');

      await expectLater(
        history.retryExchange(store, exchangeId: pending.exchangeId),
        throwsA(anything),
      );
      final row = await db.customSelect(
        'SELECT assistant_content AS content, assistant_status AS status '
        'FROM assistant_chat_turns WHERE id = ?',
        variables: <Variable<Object>>[
          Variable<String>(pending.exchangeId),
        ],
      ).getSingle();
      expect(row.data['content'], 'Original failure state.');
      expect(row.data['status'], 'failed');
    });

    test('concurrent exchanges in one conversation retain both prompts', () async {
      final first = await history.beginExchange(
        store,
        userContent: 'First question.',
      );
      final pending = await Future.wait<AssistantPendingExchange>([
        history.beginExchange(
          store,
          conversationId: first.conversationId,
          userContent: 'Concurrent question A.',
        ),
        history.beginExchange(
          store,
          conversationId: first.conversationId,
          userContent: 'Concurrent question B.',
        ),
      ]);

      expect(pending.map((exchange) => exchange.conversationId).toSet(),
          <String>{first.conversationId});
      expect(pending.map((exchange) => exchange.exchangeId).toSet(), hasLength(2));
      final turns = await history.loadConversation(
        store,
        conversationId: first.conversationId,
      );
      expect(turns, hasLength(3));
      expect(
        turns.map((turn) => turn.userContent).toSet(),
        <String>{'First question.', 'Concurrent question A.', 'Concurrent question B.'},
      );
      expect(turns.where((turn) => turn.assistantStatus == 'interrupted'),
          hasLength(3));
    });

    test('history refuses list and reopen after the active user signs out',
        () async {
      final pending = await history.beginExchange(
        store,
        userContent: 'Private conversation prompt.',
      );
      await store.security.logout();

      await expectLater(history.listConversations(store), throwsStateError);
      await expectLater(
        history.loadConversation(store, conversationId: pending.conversationId),
        throwsStateError,
      );
    });

    test('rename validates title boundaries and deletion removes scoped history',
        () async {
      final pending = await history.beginExchange(
        store,
        userContent: 'A history operation.',
      );
      await history.completeExchange(
        store,
        exchangeId: pending.exchangeId,
        assistantContent: 'Stored.',
        reports: const <AssistantJsonMap>[],
      );

      await history.renameConversation(
        store,
        conversationId: pending.conversationId,
        title: '  Reviewed title  ',
      );
      expect(
        await history.conversationTitle(
          store,
          conversationId: pending.conversationId,
        ),
        'Reviewed title',
      );
      await expectLater(
        history.renameConversation(
          store,
          conversationId: pending.conversationId,
          title: '  ',
        ),
        throwsArgumentError,
      );
      await expectLater(
        history.renameConversation(
          store,
          conversationId: pending.conversationId,
          title: List<String>.filled(101, 'x').join(),
        ),
        throwsArgumentError,
      );

      await history.deleteConversation(
        store,
        conversationId: pending.conversationId,
      );
      final orphanTurns = await db.customSelect(
        'SELECT COUNT(*) AS turnCount FROM assistant_chat_turns WHERE conversation_id = ?',
        variables: <Variable<Object>>[
          Variable<String>(pending.conversationId),
        ],
      ).getSingle();
      expect(orphanTurns.data['turnCount'], 0);
      expect(await history.listConversations(store), isEmpty);
      expect(
        await history.loadConversation(
          store,
          conversationId: pending.conversationId,
        ),
        isEmpty,
      );
    });

    test('history rows stay isolated across users and store identities', () async {
      final original = await history.beginExchange(
        store,
        userContent: 'Original store and user prompt.',
      );
      await history.completeExchange(
        store,
        exchangeId: original.exchangeId,
        assistantContent: 'Original answer.',
        reports: const <AssistantJsonMap>[],
      );

      Future<AppStore> createOtherSession({
        required String storeId,
        required String deviceId,
        required String username,
      }) async {
        LocalDatabaseService.clearInMemoryStoreForTesting();
        LocalDatabaseService.useInMemoryStoreForTesting(
          _identitySeed(storeId: storeId, deviceId: deviceId),
        );
        final other = AppStore();
        await other.runtime.initialize();
        await other.security.completeInitialAdminSetup(
          fullName: 'W21 Scoped User',
          username: username,
          password: 'W21OtherPass123',
        );
        expect(await other.security.login(username, 'W21OtherPass123'), isTrue);
        return other;
      }

      final sameStoreOtherUser = await createOtherSession(
        storeId: 'ST-W21-ISOLATED',
        deviceId: 'DV-W21-OTHER-USER',
        username: 'w21-other-user',
      );
      try {
        expect(await history.listConversations(sameStoreOtherUser), isEmpty);
        expect(
          await history.loadConversation(
            sameStoreOtherUser,
            conversationId: original.conversationId,
          ),
          isEmpty,
        );
        expect(
          await history.retryExchange(
            sameStoreOtherUser,
            exchangeId: original.exchangeId,
          ),
          isNull,
        );
        final otherUserExchange = await history.beginExchange(
          sameStoreOtherUser,
          userContent: 'Other user prompt.',
        );
        await history.completeExchange(
          sameStoreOtherUser,
          exchangeId: otherUserExchange.exchangeId,
          assistantContent: 'Other user answer.',
          reports: const <AssistantJsonMap>[],
        );
        expect(await history.listConversations(store), hasLength(1));
      } finally {
        sameStoreOtherUser.dispose();
      }

      final differentStore = await createOtherSession(
        storeId: 'ST-W21-OTHER',
        deviceId: 'DV-W21-OTHER-STORE',
        username: 'w21-other-store-user',
      );
      try {
        expect(await history.listConversations(differentStore), isEmpty);
        expect(
          await history.loadConversation(
            differentStore,
            conversationId: original.conversationId,
          ),
          isEmpty,
        );
        expect(
          await history.retryExchange(
            differentStore,
            exchangeId: original.exchangeId,
          ),
          isNull,
        );
        expect(await history.listConversations(store), hasLength(1));
      } finally {
        differentStore.dispose();
      }
    });

    test('provider preferences and consent are saved independently per provider',
        () async {
      await AssistantProviderSettingsService.savePreferredProvider(
        store: store,
        provider: AssistantProvider.gemini,
      );
      await AssistantProviderSettingsService.saveSelectedModel(
        store: store,
        provider: AssistantProvider.gemini,
        model: '  gemini-test-model  ',
      );
      await AssistantProviderSettingsService.saveThinkingLevel(
        store: store,
        provider: AssistantProvider.gemini,
        level: AssistantThinkingLevel.balanced,
      );
      await expectLater(
        AssistantProviderSettingsService.saveSelectedModel(
          store: store,
          provider: AssistantProvider.gemini,
          model: '  ',
        ),
        throwsA(isA<AssistantConversationException>().having(
          (error) => error.code,
          'code',
          'invalid_model',
        )),
      );

      expect(
        await AssistantProviderSettingsService.readPreferredProvider(store: store),
        AssistantProvider.gemini,
      );
      expect(
        await AssistantProviderSettingsService.readSelectedModel(
          store: store,
          provider: AssistantProvider.gemini,
        ),
        'gemini-test-model',
      );
      expect(
        await AssistantProviderSettingsService.readSelectedModel(
          store: store,
          provider: AssistantProvider.openAi,
        ),
        isNull,
      );
      expect(
        await AssistantProviderSettingsService.readThinkingLevel(
          store: store,
          provider: AssistantProvider.gemini,
        ),
        AssistantThinkingLevel.balanced,
      );

      await AssistantProviderSettingsService.setBusinessDataConsent(
        store: store,
        provider: AssistantProvider.gemini,
        granted: true,
      );
      expect(
        await AssistantProviderSettingsService.hasBusinessDataConsent(
          store: store,
          provider: AssistantProvider.gemini,
        ),
        isTrue,
      );
      expect(
        await AssistantProviderSettingsService.hasBusinessDataConsent(
          store: store,
          provider: AssistantProvider.openAi,
        ),
        isFalse,
      );

      store.dispose();
      await SqliteMigrationManager.shutdown(maxAttempts: 1);
      SharedPreferences.setMockInitialValues(const <String, Object>{});
      db = VentioDriftDatabase(
        NativeDatabase(File('${directory.path}/chat.sqlite')),
      );
      await db.initializeFoundation();
      SqliteMigrationManager.useDatabaseForTesting(db);
      SharedPreferencesStorePlatform.instance =
          await _SqlitePreferencesStore.attach(db);
      store = AppStore();
      await store.runtime.initialize();
      expect(await store.security.login('w21-admin', 'W21TestPass123'), isTrue);

      expect(
        await AssistantProviderSettingsService.readPreferredProvider(store: store),
        AssistantProvider.gemini,
      );
      expect(
        await AssistantProviderSettingsService.readSelectedModel(
          store: store,
          provider: AssistantProvider.gemini,
        ),
        'gemini-test-model',
      );
      expect(
        await AssistantProviderSettingsService.readThinkingLevel(
          store: store,
          provider: AssistantProvider.gemini,
        ),
        AssistantThinkingLevel.balanced,
      );
      expect(
        await AssistantProviderSettingsService.hasBusinessDataConsent(
          store: store,
          provider: AssistantProvider.gemini,
        ),
        isTrue,
      );

      await AssistantProviderSettingsService.setBusinessDataConsent(
        store: store,
        provider: AssistantProvider.gemini,
        granted: false,
      );
      expect(
        await AssistantProviderSettingsService.hasBusinessDataConsent(
          store: store,
          provider: AssistantProvider.gemini,
        ),
        isFalse,
      );
    });

    test('API key removal rejects blank keys and clears only the selected provider',
        () async {
      await expectLater(
        AssistantProviderSettingsService.saveApiKey(
          store: store,
          provider: AssistantProvider.openAi,
          apiKey: '  ',
        ),
        throwsA(isA<AssistantConversationException>().having(
          (error) => error.code,
          'code',
          'invalid_api_key',
        )),
      );
      await AssistantProviderSettingsService.saveApiKey(
        store: store,
        provider: AssistantProvider.openAi,
        apiKey: '  local-openai-test-key  ',
      );
      await AssistantProviderSettingsService.saveApiKey(
        store: store,
        provider: AssistantProvider.gemini,
        apiKey: 'local-gemini-test-key',
      );
      await AssistantProviderSettingsService.deleteApiKey(
        store: store,
        provider: AssistantProvider.openAi,
      );
      await AssistantProviderSettingsService.deleteApiKey(
        store: store,
        provider: AssistantProvider.openAi,
      );

      expect(
        await AssistantProviderSettingsService.readApiKey(
          store: store,
          provider: AssistantProvider.openAi,
        ),
        isNull,
      );
      expect(
        await AssistantProviderSettingsService.readApiKey(
          store: store,
          provider: AssistantProvider.gemini,
        ),
        'local-gemini-test-key',
      );
    });
  });
}
