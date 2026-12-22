import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/app_update_service.dart';

void main() {
  test('update manifest metadata is normalized for local version comparison',
      () {
    final update = AppUpdateInfo.fromJson(<String, dynamic>{
      'version': ' 2.7.0 ',
      'build': '31',
      'channel': ' beta ',
      'notes': <String>['Security fixes', 'Sync reliability'],
      'windows': <String, dynamic>{
        'url': 'https://releases.example.invalid/ventio-2.7.0.exe',
        'sha256': 'ABCD1234',
        'size': '812',
      },
      'required': true,
    });

    expect(update.version, '2.7.0');
    expect(update.build, 31);
    expect(update.channel, 'beta');
    expect(update.notes, <String>['Security fixes', 'Sync reliability']);
    expect(update.windowsUrl,
        'https://releases.example.invalid/ventio-2.7.0.exe');
    expect(update.sha256, 'ABCD1234');
    expect(update.sizeBytes, 812);
    expect(update.required, isTrue);
    expect(update.hasWindowsInstaller, isTrue);
    expect(update.isNewerThan('2.7.0', 30), isTrue);
    expect(update.isNewerThan('2.7.0', 31), isFalse);
    expect(update.isNewerThan('2.8.0', 1), isFalse);
  });

  test('incomplete update manifest fields do not create an install candidate',
      () {
    final update = AppUpdateInfo.fromJson(<String, dynamic>{
      'version': ' ',
      'build': 'not-a-number',
      'notes': 'metadata unavailable',
      'windows': <String, dynamic>{'url': ''},
    });

    expect(update.version, isEmpty);
    expect(update.build, 0);
    expect(update.notes, <String>['metadata unavailable']);
    expect(update.hasWindowsInstaller, isFalse);
  });
}
