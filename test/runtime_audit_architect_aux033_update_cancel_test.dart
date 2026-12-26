import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/app_update_service.dart';
import 'package:ventio/features/settings/settings_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

class _ControlledResponse extends Stream<List<int>>
    implements HttpClientResponse {
  final controller = StreamController<List<int>>();
  @override
  int get statusCode => HttpStatus.ok;
  @override
  int get contentLength => 1024;
  @override
  StreamSubscription<List<int>> listen(void Function(List<int>)? onData,
      {Function? onError, void Function()? onDone, bool? cancelOnError}) {
    final subscription = controller.stream.listen(onData,
        onError: onError, onDone: onDone, cancelOnError: cancelOnError);
    controller.add(List<int>.filled(16, 7));
    return subscription;
  }
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _ControlledRequest implements HttpClientRequest {
  _ControlledRequest(this.response);
  final _ControlledResponse response;
  @override
  Future<HttpClientResponse> close() async => response;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _ControlledClient implements HttpClient {
  final response = _ControlledResponse();
  int requests = 0;
  bool cancelled = false;
  @override
  Future<HttpClientRequest> getUrl(Uri url) async {
    requests++;
    return _ControlledRequest(response);
  }
  @override
  void close({bool force = false}) {
    if (cancelled) return;
    cancelled = force;
    if (!response.controller.isClosed) {
      // A transport may finish cleanly when forcibly closed. Exercise
      // cancellation independently of an HttpException from the response.
      response.controller.close();
    }
  }
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'M03 updater cancellation aborts a local installer download',
    (tester) async {
      final fixture = await m03OpenWidgetFixture(tester);
      addTearDown(fixture.close);
      await tester.runAsync(() => fixture.store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm03-update-cancel-view-only',
          fullName: 'M03 update cancel view-only actor',
          username: 'm03-update-cancel-view-only',
          passwordHash: '',
          roleId: 'm03-update-cancel-view-only',
        ),
        currentRole: 'M03 update cancel view-only actor',
        permissions: const <String>{AppPermission.settingsView},
        rememberLogin: false,
      ));
      final controlled = _ControlledClient();
      setAppUpdateServiceForTesting(
        AppUpdateService(downloadClientFactory: () => controlled),
      );
      addTearDown(() => setAppUpdateServiceForTesting(null));
      final fileName =
          'm03-cancelled-setup-${DateTime.now().microsecondsSinceEpoch}.exe';
      final partialInstaller = File(
        '${Directory.systemTemp.path}${Platform.pathSeparator}$fileName',
      );
      final update = AppUpdateInfo(
        version: '99.0.0',
        build: 9900,
        windowsUrl: 'https://updates.invalid/$fileName',
        sizeBytes: 1024,
      );
      AppUpdateService.status.value = AppUpdateUiState(latest: update);
      addTearDown(() {
        if (partialInstaller.existsSync()) partialInstaller.deleteSync();
        AppUpdateService.status.value = const AppUpdateUiState();
      });

      m03UseWideView(tester);
      await tester.pumpWidget(
        m03App(
          SettingsPage(
            store: fixture.store,
            onLocaleChanged: (_) {},
            onThemeModeChanged: (_) {},
            themeMode: ThemeMode.light,
          ),
        ),
      );
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(tester.element(find.byType(SettingsPage)));
      expect(fixture.store.security.hasPermission(AppPermission.settingsView), isTrue);
      expect(fixture.store.security.hasPermission(AppPermission.settingsManage), isFalse);
      await tester.tap(find.text(tr.text('about_ventio')).first);
      await tester.pumpAndSettle();
      await tester.tap(find.ancestor(of: find.text(tr.text('install_update')), matching: find.byWidgetPredicate((w) => w is FilledButton)));
      await tester.pump();

      expect(controlled.requests, 1);
      expect(AppUpdateService.status.value.downloading, isTrue);
      await tester.pump();
      expect(AppUpdateService.status.value.downloadProgress, 16 / 1024);
      await tester.tap(find.ancestor(of: find.text(tr.text('cancel')), matching: find.byWidgetPredicate((w) => w is TextButton)));
      await tester.pump();
      expect(controlled.cancelled, isTrue);
      await tester.runAsync(() async {
        final deadline = DateTime.now().add(const Duration(seconds: 5));
        while ((!partialInstaller.existsSync() || partialInstaller.lengthSync() < 16) &&
            DateTime.now().isBefore(deadline)) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
      });

      await tester.pumpAndSettle();
      expect(AppUpdateService.status.value.downloading, isFalse);
      expect(AppUpdateService.status.value.downloadProgress, isNull);
      expect(AppUpdateService.status.value.downloadedInstallerPath, isNull);
      expect(partialInstaller.existsSync(), isTrue);
      expect(
        await tester.runAsync(partialInstaller.readAsBytes),
        List<int>.filled(16, 7),
      );
      final reopenedPath = await tester.runAsync(
        () => AppUpdateService().getDownloadedInstallerPath(update),
      );
      expect(reopenedPath, isNull);
      expect(
        find.ancestor(of: find.text(tr.text('install_update')), matching: find.byWidgetPredicate((w) => w is FilledButton)),
        findsOneWidget,
      );
    },
    skip: !Platform.isWindows,
  );
}
