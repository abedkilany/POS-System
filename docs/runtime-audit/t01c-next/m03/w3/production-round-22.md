# M03-W3 T01c Production Round 22 — SYS-014 Direct pairing seam review

## Scope and dispositions

Reviewed the five `SYS-014.*` keys assigned to M03-W3 in the pinned central ledger. Each is currently `PARTIAL / UNRESOLVED`. Proposed categories are `TEST_ONLY` for `.normal`, `.invalid_boundary`, and `.permissions`, and `ENVIRONMENT` for `.retry_idempotency` and `.sync`. Status stays PARTIAL/open for all five. Per-key route and next-step evidence is in `triage-SYS-014-*.md`.

## Findings

The Settings Direct connect dialog calls `claimPairingCode` after only a local nonblank-code check; a blank-code case and the explicit `syncManage` denial can be tested before network access. A successful claim can use a controlled loopback HTTP endpoint and independent local identity readback. Replay semantics require the receiver's durable one-time claim state; peer synchronization requires a controlled Direct Host/Client signaling and data-channel environment. The old Round 01 broad note that all covered pairing paths require live external access did not distinguish these local/testable and receiver-owned boundaries.

Related W1 artifacts were found at their pinned W1 head. `test/runtime_audit_t01c_m03_w1_direct_pairing_persistence_test.dart` drives Host code creation in Settings with an HTTP MockClient and SQLite-backed persistence; the W1 concurrency witness suppresses a second code-create tap while the first request is pending. These are not counted as W3 client-claim, durable receiver replay, or peer-sync evidence. Manager should consider this cross-lane material only after verifying requirement semantics and preserving each lane's ownership.

No exact worker witness is linked for these rows in the central ledger. Candidate tests are not claimed or credited; this batch only maps safe test scope and prerequisites.

## Scope counts

Pinned central W3 scope: 52 open = 41 PARTIAL, 7 MISSING, 4 BLOCKED; categories = 36 UNRESOLVED, 7 TEST_ONLY, 8 IMPLEMENTATION_DEFECT, 1 ENVIRONMENT. Across proposals in Rounds 18–22, proposed statuses are 41 PARTIAL, 5 MISSING, 6 BLOCKED; categories become 20 UNRESOLVED, 15 TEST_ONLY, 8 IMPLEMENTATION_DEFECT, 7 ENVIRONMENT, 2 FUNCTIONAL_DECISION. Central ledger remains unchanged pending independent review.

No test, analyzer, build, app, browser, Actions, external service, or production data was run or contacted. All execution remains `NOT_RUN`.
