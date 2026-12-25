import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/features/maintenance/diagnostics_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  testWidgets('AUX-043 maintenance-view actor can copy startup timing report',
      (tester) async {
    final fixture = await m03OpenWidgetFixture(tester);
    await fixture.store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'm03-view-only-startup-timing',
        fullName: 'M03 view-only startup timing',
        username: 'm03-view-only-startup-timing',
        passwordHash: '',
        roleId: 'm03-view-only-startup-timing',
      ),
      currentRole: 'm03-view-only-startup-timing',
      permissions: const <String>{AppPermission.maintenanceView},
      rememberLogin: false,
    );
    final captured = Completer<String>();
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        final args = call.arguments as Map<Object?, Object?>;
        if (!captured.isCompleted) captured.complete(args['text'] as String);
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );

    await tester.pumpWidget(
      m03App(Scaffold(body: DiagnosticsPage(store: fixture.store))),
    );
    await tester.pumpAndSettle();
    final tr = AppLocalizations.of(
      tester.element(find.byType(DiagnosticsPage)),
    );
    expect(fixture.store.security.hasPermission(AppPermission.maintenanceManage),
        isFalse);
    final copyButton = find.widgetWithText(TextButton, tr.text('copy'));
    expect(copyButton, findsOneWidget);
    await tester.tap(copyButton);
    final report = await tester.runAsync(
      () => captured.future.timeout(const Duration(seconds: 5)),
    );
    expect(report, isNotEmpty);
  });
}
