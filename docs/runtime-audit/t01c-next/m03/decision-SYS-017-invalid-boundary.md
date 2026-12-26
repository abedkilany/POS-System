# Manager review — SYS-017.invalid_boundary

- Tracking owner/lane: M03 / M03-W2.
- Authority: central ownership ledger `78c54d9de4556c1e0d3ec93216329c5f79d5f00e`; `after_status` is authoritative.
- Current disposition: `PARTIAL / UNRESOLVED`.
- Worker proposal: `ACCEPTED_NOT_RUN / TEST_ONLY`, pending central architect review.
- Manager review: support the proposal for independent central review. This is a bounded disabled-auto-retry case on the indexed controller; it does not claim broader retry correctness or runtime execution.
- Execution: `NOT_RUN`; test source was reviewed statically only.

## Source and witness checked

- Source revision: `02b8cef554d2caf26b485b6813e366963d97ee49`.
- Source: `lib/core/sync_unified/unified_auto_sync_controller.dart:189-228, 273-301, 307-330, 373-401`. `start()` schedules the client sync path only when the client role, valid LAN configuration, and `autoSyncEnabled` are true. The store-change and timer routes also gate automatic client retries on that setting.
- Test revision: `f308c02f6f79eb8e070779b5c1bc7918bd5ab1ae`.
- Test: `test/runtime_audit_t01c_m03_w2_auto_retry_disabled_boundary_test.dart:15-108`.
- Selector: `SYS-017 disabled automatic retry preserves a due failed Host queue`.
- Full-file SHA-256: `010076e0e4da1bb73636cfaa186d182e9c40c9e23cb2e35a3f13dd018d4a4787` (independently computed during review).
- Fixture: file-backed SQLite `M03Fixture.open(file: client.sqlite, role: client, syncMode: lanOnly)` and a controlled loopback Host. The queue item is explicitly marked failed with a due `next_retry_at`; LAN settings set `autoSyncEnabled: false`.

## Independently derived outcome

For a due failed Host queue item while automatic sync is disabled, the bounded controller start should not send an HTTP request or change the queue state. The witness asserts zero requests, the in-memory queue remains failed, and independent SQLite reads show unchanged status, attempt count, and due timestamp. These expected values are seeded before the action and are not inferred from a run. This directly addresses the ledger's missing invalid/threshold boundary evidence for the indexed automatic retry operation.

The test was not run or compiled. No central ledger row changed in this manager branch. The proposal remains subject to the central architect's independent review.
