# Manager review — AUX-069.retry_idempotency

- Tracking owner/lane: M03 / M03-W1.
- Authority: central ownership ledger `78c54d9de4556c1e0d3ec93216329c5f79d5f00e`; `after_status` is authoritative.
- Current disposition: `MISSING / UNRESOLVED`.
- Worker proposal: `ACCEPTED_NOT_RUN / TEST_ONLY`, pending central architect review.
- Manager review: support the proposal. The same one-time code is the replay identity; the actual Settings Setup route is exercised, and the test checks both request cardinality and local side effects after rollback. Scope remains limited to same-code replay after a failed initial snapshot.
- Execution: `NOT_RUN`; no runtime result is claimed.

## Source and candidate checked

- Source revision: `d6393a9102c40855411917c4888b567f26b2b320`.
- Client route: `lib/features/settings/sync_setup_page_pairing.dart:170-235`; it claims the code, attempts the initial snapshot, and rolls back provisional local pairing state if snapshot apply fails.
- Client request: `lib/core/services/direct_control_plane_service_methods_02.dart:25-42`; the claim request does not add an idempotency key.
- Server replay contract: `server_api/sync/pairing/claim.js:80-100` rejects an already-claimed one-time code with HTTP 409.
- Test revision: `d6393a9102c40855411917c4888b567f26b2b320`.
- Test: `test/runtime_audit_t01c_m03_w1_direct_pairing_single_use_retry_test.dart:18-231`.
- Selector: `same used Direct code is rejected after post-claim rollback`.
- Full-file SHA-256: `de8536f6c54104b9f33615864202fdc17c34e90dcf5c3ac991a683b069e6ed84` (independently recomputed during review).
- Fixture: file-backed `M03Fixture` for a Direct client, with a loopback HTTP/WebSocket Host fixture that permits the first claim, injects failure during the initial snapshot, and returns the repository-defined 409 on the repeated same-code claim.

## Independent expected outcome and scope

The repository server marks a pairing code claimed atomically and rejects subsequent use. Given that documented contract, a post-claim snapshot failure followed by replay of the same code should not start a second snapshot or persist provisional identity/settings. The candidate asserts two claim attempts, no additional snapshot manifest after rollback, exact runtime and SQLite identity preimages, unchanged Direct settings, and the same preimages after reopening the file-backed fixture. These expectations are derived from the one-time claim contract and pre-action preimages; the test was not run.

The loopback fixture models the server's source-defined 409 and does not inspect the server database. The claim is limited to the client route's same-code replay behavior; it does not cover successful retry using a new code or broader pairing recovery. No central ledger row is edited here. Submit the proposal for central independent review.
