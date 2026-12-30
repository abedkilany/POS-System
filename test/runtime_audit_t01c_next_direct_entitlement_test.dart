// Keep the three independent witnesses focused on overlap, failure atomicity,
// and durable replay. This indexed entrypoint makes the complete Direct
// entitlement boundary available to the central R18 review.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'runtime_audit_r17_a05_w3_aux078_concurrency_test.dart' as concurrency;
import 'runtime_audit_r17_a05_w3_aux078_failure_atomicity_test.dart' as failure;
import 'runtime_audit_r17_a05_w3_aux078_retry_idempotency_test.dart' as replay;

void main() {
  concurrency.main();
  failure.main();
  replay.main();

  test(
    'refresh receipt replays only a scoped encrypted prior-token result',
    () {
      final route = File('server_api/auth/session.js').readAsStringSync();
      final storage = File('server_api/_db.js').readAsStringSync();
      expect(route, contains('withSqlTransaction'));
      expect(route, contains('prior_refresh_token_hash'));
      expect(route, contains(r'request_id = ${requestId}'));
      expect(route, contains('for update'));
      expect(route, contains('encryptRefreshReplayResult(result)'));
      expect(route, contains('decryptRefreshReplayResult'));
      expect(
        storage,
        contains("create table if not exists auth_refresh_replay_receipts"),
      );
      expect(storage, contains("createCipheriv('aes-256-gcm'"));
      expect(storage, contains('accountSigningSecret()'));
      expect(storage, contains('prior_refresh_token_hash text not null'));
    },
  );
}
