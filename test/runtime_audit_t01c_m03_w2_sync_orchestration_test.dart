import 'package:flutter_test/flutter_test.dart';

import '../lib/core/sync_unified/sync_contracts.dart';
import '../lib/core/sync_unified/sync_transport_adapter.dart';
import '../lib/core/sync_unified/unified_sync_orchestration.dart';

void main() {
  test('unified sync forwards the push cursor and aggregates the pull result',
      () async {
    final request = UnifiedSyncPushRequest(
      deviceId: 'device-fixture-7',
      deviceToken: 'token-fixture-9',
      cursor: const UnifiedSyncCursor(value: 'local-before'),
    );
    final pushedCursor = UnifiedCursorEnvelope(
      value: 'host-after-push',
      generatedAt: DateTime.utc(2025, 1, 2, 3, 4, 5),
      source: 'host-fixture',
    );
    final pulledCursor = UnifiedCursorEnvelope(
      value: 'host-after-pull',
      generatedAt: DateTime.utc(2025, 1, 2, 3, 5, 5),
      source: 'host-fixture',
    );
    UnifiedSyncPullRequest? observedPull;
    var compactCalls = 0;

    final result = await runUnifiedSyncOrchestration(
      label: 'Fixture transport',
      pushRequest: request,
      pushPending: (received) async {
        expect(received.deviceId, request.deviceId);
        expect(received.deviceToken, request.deviceToken);
        expect(received.cursor.value, 'local-before');
        return UnifiedSyncResult(
          ok: true,
          message: 'push complete',
          pushed: 2,
          cursor: pushedCursor,
        );
      },
      pullChanges: (received) async {
        observedPull = received;
        return UnifiedSyncResult(
          ok: true,
          message: 'pull complete',
          pulled: 3,
          cursor: pulledCursor,
        );
      },
      rebuildFromHostSnapshot: ({onProgress}) async =>
          throw StateError('repair must not run after a successful pull'),
      compactAfterSuccessfulSync: () async {
        compactCalls += 1;
      },
    );

    expect(observedPull, isNotNull);
    expect(observedPull!.deviceId, 'device-fixture-7');
    expect(observedPull!.deviceToken, 'token-fixture-9');
    expect(observedPull!.cursor.value, 'host-after-push');
    expect(observedPull!.cursor.generatedAt, pushedCursor.generatedAt);
    expect(observedPull!.cursor.source, 'host-fixture');
    expect(result.ok, isTrue);
    expect(result.pushed, 2);
    expect(result.pulled, 3);
    expect(result.cursor.value, 'host-after-pull');
    expect(result.restoredSnapshot, isFalse);
    expect(compactCalls, 1);
  });
}
