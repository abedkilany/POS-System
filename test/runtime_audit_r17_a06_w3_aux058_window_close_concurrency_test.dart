import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/app.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

const MethodChannel _windowLifecycle = MethodChannel('ventio/window_lifecycle');
const StandardMethodCodec _codec = StandardMethodCodec();

Future<ByteData?> _nativeCall(String method) =>
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .handlePlatformMessage(
  _windowLifecycle.name,
  _codec.encodeMethodCall(MethodCall(method)),
  null,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'overlapping native close requests drain the app once and preserve committed SQLite state',
    (tester) async {
      final directory =
          await Directory.systemTemp.createTemp('audit-r17-a06-aux058-');
      final databaseFile = File('${directory.path}/window-close.sqlite');
      final fixture = (await tester.runAsync(
        () => M03Fixture.open(file: databaseFile),
      ))!;
      addTearDown(() async {
        await fixture.close();
        if (await directory.exists()) {
          await directory.delete(recursive: true);
        }
      });

      await LocalDatabaseService.setString(
        'r17_a06_aux058_window_close_fixture',
        'committed-before-window-close',
      );
      final nativeCloseStarted = Completer<void>();
      final releaseNativeClose = Completer<void>();
      var allowCloseRequests = 0;
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(_windowLifecycle, (call) async {
        if (call.method == 'allowClose') {
          allowCloseRequests++;
          if (!nativeCloseStarted.isCompleted) nativeCloseStarted.complete();
          await releaseNativeClose.future;
        }
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(_windowLifecycle, null));

      await tester.pumpWidget(const VentioApp());
      await tester.pumpAndSettle();

      final firstClose = _nativeCall('requestClose');
      await nativeCloseStarted.future;
      await _nativeCall('requestClose');
      expect(allowCloseRequests, 1);

      releaseNativeClose.complete();
      await firstClose;
      expect(allowCloseRequests, 1);

      await tester.pumpWidget(const SizedBox.shrink());
      await LocalDatabaseService.resetForTesting();
      final reopened = VentioDriftDatabase(NativeDatabase(databaseFile));
      try {
        await reopened.initializeFoundation();
        final persisted = await reopened.customSelect(
          "SELECT value FROM settings WHERE key = 'r17_a06_aux058_window_close_fixture'",
        ).getSingle();
        expect(
          persisted.read<String>('value'),
          'committed-before-window-close',
        );
      } finally {
        await reopened.close();
      }
    },
  );
}
