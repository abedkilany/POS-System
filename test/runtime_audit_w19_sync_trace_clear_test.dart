import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/sync_diagnostics_log.dart';

void main() {
  setUp(SyncDiagnosticsLog.clear);
  tearDown(SyncDiagnosticsLog.clear);

  test('clear sync trace removes only trace lines and tolerates an empty trace',
      () {
    SyncDiagnosticsLog.add('[SYNC_TRACE] push started');
    SyncDiagnosticsLog.add('[DIRECT_WEBRTC] state=connected');
    SyncDiagnosticsLog.add('[SYNC_TRACE] pull completed');

    SyncDiagnosticsLog.clearSyncTrace();

    expect(SyncDiagnosticsLog.syncTraceLines, isEmpty);
    expect(SyncDiagnosticsLog.lines.value, hasLength(1));
    expect(SyncDiagnosticsLog.lines.value.single,
        contains('[DIRECT_WEBRTC] state=connected'));

    SyncDiagnosticsLog.clearSyncTrace();
    expect(SyncDiagnosticsLog.lines.value, hasLength(1));
    expect(SyncDiagnosticsLog.lines.value.single,
        contains('[DIRECT_WEBRTC] state=connected'));

    SyncDiagnosticsLog.clear();
    SyncDiagnosticsLog.clearSyncTrace();
    expect(SyncDiagnosticsLog.lines.value, isEmpty);
  });
}
