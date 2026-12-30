import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('mounted pairing status polls are scoped, spaced, and stale-safe', () {
    final page = File(
      'lib/features/settings/settings_page_sync_pairing_actions.dart',
    ).readAsStringSync();
    final settings = File(
      'lib/features/settings/settings_page_sync.dart',
    ).readAsStringSync();
    final server = File('server_api/sync/pairing/status.js').readAsStringSync();

    expect(page, contains('now.difference(lastCheck).inSeconds >= 5'));
    expect(page, contains('_directPairingStatusInFlight'));
    expect(page, contains('generation != _directPairingStatusGeneration'));
    expect(page, contains('code != _latestDirectPairingCode.trim()'));
    expect(settings, contains('bool _directPairingStatusInFlight = false'));
    expect(
      page,
      contains('hasPermission(AppPermission.syncManage)'),
      reason:
          'Consumed status may update the local registry only with syncManage.',
    );

    expect(server, contains("allowedRoles: ['host']"));
    expect(server, contains("allowedTransports: ['direct']"));
    expect(server, contains("status = row.claimed_at"));
    expect(server, contains("? 'consumed'"));
    expect(server, contains("? 'expired'"));
    expect(server, isNot(contains('pairingCode')));
    expect(server, isNot(contains('deviceToken')));
  });
}
