import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/barcode_feedback_service.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/settings/settings_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Widget _settings(AppStore store) => MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const [Locale('en'), Locale('ar'), Locale('fr')],
      home: Scaffold(
        body: SettingsPage(
          onLocaleChanged: (_) {},
          onThemeModeChanged: (_) {},
          themeMode: ThemeMode.system,
          store: store,
        ),
      ),
    );

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets('M02-W1 Settings device feedback control reaches barcode feedback service', (tester) async {
    tester.view.physicalSize = const Size(1100, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final store = (await tester.runAsync(support.readyPhase5SqliteStore))!;
    const permissions = {AppPermission.settingsView};
    await tester.runAsync(() => store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'm02-w1-feedback-settings-viewer',
        fullName: 'Feedback settings viewer',
        username: 'm02-w1-feedback-settings-viewer',
        passwordHash: '',
        roleId: 'm02-w1-feedback-settings-viewer',
        extraPermissions: permissions,
      ),
      currentRole: 'Feedback settings viewer',
      permissions: permissions,
      rememberLogin: false,
    ));

    await tester.runAsync(() async {
      final deadline = DateTime.now().add(const Duration(seconds: 2));
      while (!BarcodeFeedbackService.canPlayNow) {
        if (DateTime.now().isAfter(deadline)) {
          throw StateError('Barcode feedback cooldown did not expire.');
        }
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
    });

    await tester.pumpWidget(_settings(store));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Devices'));
    await tester.pumpAndSettle();
    final feedbackButton = find.widgetWithText(OutlinedButton, 'Test feedback');
    expect(feedbackButton, findsOneWidget);
    expect(BarcodeFeedbackService.canPlayNow, isTrue);
    await tester.tap(feedbackButton);
    await tester.pump();

    await tester.runAsync(() async {
      final deadline = DateTime.now().add(const Duration(seconds: 2));
      while (BarcodeFeedbackService.canPlayNow) {
        if (DateTime.now().isAfter(deadline)) {
          throw StateError('Settings feedback action did not enter the service cooldown.');
        }
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
    });
    expect(BarcodeFeedbackService.canPlayNow, isFalse);
  });
}
