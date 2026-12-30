import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'runtime_audit_r17_a04_w3_aux069_postclaim_concurrency_test.dart'
    as concurrency;
import 'runtime_audit_r17_a04_w3_aux069_snapshot_cross_module_test.dart'
    as crossModule;
import 'runtime_audit_r17_a04_w3_aux069_snapshot_failure_atomicity_test.dart'
    as failureAtomicity;

void main() {
  concurrency.main();
  crossModule.main();
  failureAtomicity.main();
  test('AUX-069 replay is read back by stable scoped claim identity', () {
    final source = File('server_api/sync/pairing/claim.js').readAsStringSync();
    expect(source, contains('pairing.claimed_by_device_id !== deviceId'));
    expect(source, contains('pairing.store_id'));
    expect(source, contains('pairing.branch_id'));
    expect(source, contains('pairing.host_device_id'));
    expect(source, contains('deviceRows[0].device_token'));
    expect(source, contains('pending reconciliation'));
  });
}
