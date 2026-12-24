import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/startup_timing_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('startup report save writes readable content to its returned file',
      () async {
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    final support = Directory.systemTemp.createTempSync('m03-startup-report-');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'getApplicationSupportDirectory') {
        return support.path;
      }
      throw PlatformException(code: 'unexpected_method', message: call.method);
    });
    addTearDown(() async {
      messenger.setMockMethodCallHandler(channel, null);
      if (support.existsSync()) await support.delete(recursive: true);
    });

    final savedPath = await StartupTimingService.saveTextReport();

    expect(savedPath, isNotNull);
    final output = File(savedPath!);
    expect(await output.exists(), isTrue);
    expect(output.parent.path, '${support.path}/startup_reports');
    expect(await output.readAsString(), contains('Startup timing report'));
  });
}
