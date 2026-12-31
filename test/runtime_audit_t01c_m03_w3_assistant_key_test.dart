import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/features/assistant/assistant_provider.dart';
import 'package:ventio/features/assistant/assistant_chat_page.dart';
import 'package:ventio/features/assistant/assistant_provider_settings_page.dart';
import 'package:ventio/features/assistant/assistant_provider_settings_service.dart';
import 'package:ventio/features/settings/settings_page.dart';
import 'package:ventio/models/app_user.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  testWidgets(
    'M03 assistant settings remove the selected provider key',
    (tester) async {
      final fixture = await m03OpenWidgetFixture(tester);
      const provider = AssistantProvider.gemini;
      await AssistantProviderSettingsService.saveApiKey(
        store: fixture.store,
        provider: provider,
        apiKey: 'M03-fixture-provider-key',
      );
      expect(
        await AssistantProviderSettingsService.hasApiKey(
          store: fixture.store,
          provider: provider,
        ),
        isTrue,
      );

      await tester.pumpWidget(
        m03App(AssistantProviderSettingsPage(store: fixture.store)),
      );
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(
        tester.element(find.byType(AssistantProviderSettingsPage)),
      );
      await tester.tap(find.widgetWithText(
        OutlinedButton,
        tr.text('assistant_remove_key'),
      ));
      await tester.pumpAndSettle();

      expect(
        await AssistantProviderSettingsService.hasApiKey(
          store: fixture.store,
          provider: provider,
        ),
        isFalse,
      );
      expect(find.text(tr.text('assistant_key_removed')), findsOneWidget);
      expect(find.widgetWithText(OutlinedButton, tr.text('assistant_remove_key')),
          findsNothing);
    },
  );

  testWidgets(
    'M03 assistant settings remove key from platform storage',
    (tester) async {
      final secureStorage = <String, String>{};
      final fixture = (await tester.runAsync(
        () => M03Fixture.open(secureStorageValues: secureStorage),
      ))!;
      const provider = AssistantProvider.gemini;
      const key = 'M03-physical-storage-key';
      await AssistantProviderSettingsService.saveApiKey(
        store: fixture.store,
        provider: provider,
        apiKey: key,
      );
      expect(secureStorage.values, contains(key));

      await tester.pumpWidget(
        m03App(AssistantProviderSettingsPage(store: fixture.store)),
      );
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(
        tester.element(find.byType(AssistantProviderSettingsPage)),
      );
      await tester.tap(find.widgetWithText(
        OutlinedButton,
        tr.text('assistant_remove_key'),
      ));
      await tester.pumpAndSettle();

      expect(secureStorage.values, isNot(contains(key)));
      expect(
        await AssistantProviderSettingsService.hasApiKey(
          store: fixture.store,
          provider: provider,
        ),
        isFalse,
      );
      expect(find.text(tr.text('assistant_key_removed')), findsOneWidget);
    },
  );

  testWidgets(
    'M03 removed assistant key remains absent after a fresh store restart',
    (tester) async {
      final secureStorage = <String, String>{};
      final fixture = (await tester.runAsync(
        () => M03Fixture.open(secureStorageValues: secureStorage),
      ))!;
      const provider = AssistantProvider.gemini;
      const key = 'M03-restart-provider-key';
      await AssistantProviderSettingsService.saveApiKey(
        store: fixture.store,
        provider: provider,
        apiKey: key,
      );
      expect(secureStorage.values, contains(key));

      await tester.pumpWidget(
        m03App(AssistantProviderSettingsPage(store: fixture.store)),
      );
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(
        tester.element(find.byType(AssistantProviderSettingsPage)),
      );
      await tester.tap(find.widgetWithText(
        OutlinedButton,
        tr.text('assistant_remove_key'),
      ));
      await tester.pumpAndSettle();
      expect(secureStorage.values, isNot(contains(key)));

      await fixture.store.runtime.prepareForShutdown();
      await LocalDatabaseService.resetForTesting();
      final reopened = (await tester.runAsync(
        () => M03Fixture.open(secureStorageValues: secureStorage),
      ))!;
      expect(
        await AssistantProviderSettingsService.hasApiKey(
          store: reopened.store,
          provider: provider,
        ),
        isFalse,
      );
      expect(secureStorage.values, isNot(contains(key)));
    },
  );

  testWidgets(
    'M03 secure-storage delete failure retains assistant key and UI state',
    (tester) async {
      final secureStorage = <String, String>{};
      final fixture = (await tester.runAsync(
        () => M03Fixture.open(secureStorageValues: secureStorage),
      ))!;
      const provider = AssistantProvider.gemini;
      const key = 'M03-delete-failure-key';
      await AssistantProviderSettingsService.saveApiKey(
        store: fixture.store,
        provider: provider,
        apiKey: key,
      );
      const channel = MethodChannel(
        'plugins.it_nomads.com/flutter_secure_storage',
      );
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'delete') {
          throw PlatformException(code: 'simulated_secure_delete_failure');
        }
        if (call.method == 'read') {
          return secureStorage[call.arguments['key'] as String];
        }
        throw MissingPluginException(call.method);
      });

      await tester.pumpWidget(
        m03App(AssistantProviderSettingsPage(store: fixture.store)),
      );
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(
        tester.element(find.byType(AssistantProviderSettingsPage)),
      );
      final remove = find.widgetWithText(
        OutlinedButton,
        tr.text('assistant_remove_key'),
      );
      await tester.tap(remove);
      await tester.pumpAndSettle();

      expect(secureStorage.values, contains(key));
      expect(
        await AssistantProviderSettingsService.hasApiKey(
          store: fixture.store,
          provider: provider,
        ),
        isTrue,
      );
      expect(remove, findsOneWidget);
      expect(find.text(tr.text('assistant_key_removed')), findsNothing);
    },
  );

  testWidgets(
    'M03 assistant key removal serializes overlapping UI requests',
    (tester) async {
      final secureStorage = <String, String>{};
      final fixture = (await tester.runAsync(
        () => M03Fixture.open(secureStorageValues: secureStorage),
      ))!;
      const provider = AssistantProvider.gemini;
      const key = 'M03-concurrent-remove-key';
      await AssistantProviderSettingsService.saveApiKey(
        store: fixture.store,
        provider: provider,
        apiKey: key,
      );
      final releaseDelete = Completer<void>();
      var deleteCalls = 0;
      const channel = MethodChannel(
        'plugins.it_nomads.com/flutter_secure_storage',
      );
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'delete') {
          deleteCalls++;
          await releaseDelete.future;
          secureStorage.remove(call.arguments['key'] as String);
          return null;
        }
        if (call.method == 'read') {
          return secureStorage[call.arguments['key'] as String];
        }
        throw MissingPluginException(call.method);
      });

      await tester.pumpWidget(
        m03App(AssistantProviderSettingsPage(store: fixture.store)),
      );
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(
        tester.element(find.byType(AssistantProviderSettingsPage)),
      );
      final remove = find.widgetWithText(
        OutlinedButton,
        tr.text('assistant_remove_key'),
      );
      await tester.tap(remove);
      await tester.pump();
      expect(tester.widget<OutlinedButton>(remove).onPressed, isNull);
      expect(deleteCalls, 1);

      releaseDelete.complete();
      await tester.pumpAndSettle();
      expect(deleteCalls, 1);
      expect(secureStorage.values, isNot(contains(key)));
      expect(find.text(tr.text('assistant_key_removed')), findsOneWidget);
    },
  );

  testWidgets(
    'M03 restricted session cannot open assistant provider key settings',
    (tester) async {
      m03UseWideView(tester);
      final fixture = await m03OpenWidgetFixture(tester);
      await fixture.store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm03-no-assistant-settings',
          fullName: 'M03 restricted assistant settings',
          username: 'm03-no-assistant-settings',
          passwordHash: '',
          roleId: 'm03-no-assistant-settings-role',
        ),
        currentRole: 'm03-no-assistant-settings-role',
        permissions: const <String>{},
        rememberLogin: false,
      );
      await tester.pumpWidget(
        m03App(SettingsPage(
          onLocaleChanged: (_) {},
          onThemeModeChanged: (_) {},
          themeMode: ThemeMode.light,
          store: fixture.store,
        )),
      );
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(tester.element(find.byType(SettingsPage)));

      expect(find.byType(AssistantProviderSettingsPage), findsNothing);
      expect(find.text(tr.text('assistant_settings_title')), findsNothing);
    },
  );

  testWidgets(
    'M03 assistant chat reflects provider key removal from settings',
    (tester) async {
      final fixture = await m03OpenWidgetFixture(tester);
      const provider = AssistantProvider.gemini;
      await AssistantProviderSettingsService.saveApiKey(
        store: fixture.store,
        provider: provider,
        apiKey: 'M03-cross-module-provider-key',
      );
      await AssistantProviderSettingsService.savePreferredProvider(
        store: fixture.store,
        provider: provider,
      );
      await AssistantProviderSettingsService.saveSelectedModel(
        store: fixture.store,
        provider: provider,
        model: 'gemini-2.0-flash',
      );
      await AssistantProviderSettingsService.setBusinessDataConsent(
        store: fixture.store,
        provider: provider,
        granted: true,
      );

      await tester.pumpWidget(m03App(AssistantChatPage(store: fixture.store)));
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(
        tester.element(find.byType(AssistantChatPage)),
      );
      expect(find.text(tr.text('assistant_setup_required')), findsNothing);
      await tester.tap(find.text(tr.text('assistant_settings_open')));
      await tester.pumpAndSettle();
      final remove = find.widgetWithText(
        OutlinedButton,
        tr.text('assistant_remove_key'),
      );
      expect(remove, findsOneWidget);
      await tester.tap(remove);
      await tester.pumpAndSettle();
      expect(find.text(tr.text('assistant_key_removed')), findsOneWidget);

      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text(tr.text('assistant_setup_required')), findsOneWidget);
      expect(
        await AssistantProviderSettingsService.hasApiKey(
          store: fixture.store,
          provider: provider,
        ),
        isFalse,
      );
    },
  );

  testWidgets(
    'M03 retrying assistant provider save keeps one stable credential',
    (tester) async {
      final secureStorage = <String, String>{};
      final fixture = (await tester.runAsync(
        () => M03Fixture.open(secureStorageValues: secureStorage),
      ))!;
      const provider = AssistantProvider.gemini;
      const key = 'M03-idempotent-provider-key';
      await AssistantProviderSettingsService.savePreferredProvider(
        store: fixture.store,
        provider: provider,
      );

      await tester.pumpWidget(
        m03App(AssistantProviderSettingsPage(store: fixture.store)),
      );
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(
        tester.element(find.byType(AssistantProviderSettingsPage)),
      );
      final fields = find.byType(TextField);
      await tester.enterText(fields.at(0), 'gemini-2.0-flash');
      await tester.enterText(fields.at(1), key);
      final save = find.widgetWithText(
        FilledButton,
        tr.text('assistant_save_provider'),
      );
      await tester.tap(save);
      await tester.pumpAndSettle();
      await tester.tap(save);
      await tester.pumpAndSettle();

      expect(secureStorage.values, [key]);
      expect(
        await AssistantProviderSettingsService.readApiKey(
          store: fixture.store,
          provider: provider,
        ),
        key,
      );
      expect(
        await AssistantProviderSettingsService.readSelectedModel(
          store: fixture.store,
          provider: provider,
        ),
        'gemini-2.0-flash',
      );
    },
  );

  testWidgets(
    'M03 assistant provider save serializes while secure storage is writing',
    (tester) async {
      final secureStorage = <String, String>{};
      final fixture = (await tester.runAsync(
        () => M03Fixture.open(secureStorageValues: secureStorage),
      ))!;
      const provider = AssistantProvider.gemini;
      const key = 'M03-concurrent-provider-key';
      await AssistantProviderSettingsService.savePreferredProvider(
        store: fixture.store,
        provider: provider,
      );
      final releaseWrite = Completer<void>();
      var writeCalls = 0;
      const channel = MethodChannel(
        'plugins.it_nomads.com/flutter_secure_storage',
      );
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'write') {
          writeCalls++;
          await releaseWrite.future;
          secureStorage[call.arguments['key'] as String] =
              call.arguments['value'] as String;
          return null;
        }
        if (call.method == 'read') {
          return secureStorage[call.arguments['key'] as String];
        }
        throw MissingPluginException(call.method);
      });

      await tester.pumpWidget(
        m03App(AssistantProviderSettingsPage(store: fixture.store)),
      );
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(
        tester.element(find.byType(AssistantProviderSettingsPage)),
      );
      final fields = find.byType(TextField);
      await tester.enterText(fields.at(0), 'gemini-2.0-flash');
      await tester.enterText(fields.at(1), key);
      final save = find.widgetWithText(
        FilledButton,
        tr.text('assistant_save_provider'),
      );
      await tester.tap(save);
      await tester.pump();
      expect(writeCalls, 1);
      expect(tester.widget<FilledButton>(save).onPressed, isNull);

      releaseWrite.complete();
      await tester.pumpAndSettle();
      expect(writeCalls, 1);
      expect(secureStorage.values, [key]);
    },
  );

  testWidgets(
    'M03 assistant provider save failure exposes no stored credential',
    (tester) async {
      final secureStorage = <String, String>{};
      final fixture = (await tester.runAsync(
        () => M03Fixture.open(secureStorageValues: secureStorage),
      ))!;
      const provider = AssistantProvider.gemini;
      await AssistantProviderSettingsService.savePreferredProvider(
        store: fixture.store,
        provider: provider,
      );
      const channel = MethodChannel(
        'plugins.it_nomads.com/flutter_secure_storage',
      );
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'write') {
          throw PlatformException(code: 'simulated_secure_write_failure');
        }
        if (call.method == 'read') {
          return secureStorage[call.arguments['key'] as String];
        }
        throw MissingPluginException(call.method);
      });

      await tester.pumpWidget(
        m03App(AssistantProviderSettingsPage(store: fixture.store)),
      );
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(
        tester.element(find.byType(AssistantProviderSettingsPage)),
      );
      final fields = find.byType(TextField);
      await tester.enterText(fields.at(0), 'gemini-2.0-flash');
      await tester.enterText(fields.at(1), 'M03-failed-provider-key');
      await tester.tap(find.widgetWithText(
        FilledButton,
        tr.text('assistant_save_provider'),
      ));
      await tester.pumpAndSettle();

      expect(secureStorage, isEmpty);
      expect(
        await AssistantProviderSettingsService.hasApiKey(
          store: fixture.store,
          provider: provider,
        ),
        isFalse,
      );
      expect(find.text(tr.text('assistant_saved')), findsNothing);
      expect(find.widgetWithText(OutlinedButton, tr.text('assistant_remove_key')),
          findsNothing);
    },
  );
}
