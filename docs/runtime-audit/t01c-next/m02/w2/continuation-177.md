# M02-W2 continuation 177 — AUX-061 failure candidate

**Candidate commit:** `839f651c7ce39d6ff3f41beb96dd2e349ef0c385` on `audit/t01c/closeout/m02/w2`.

**Proposal for manager review:** `AUX-061.failure_atomicity` → `PARTIAL / IMPLEMENTATION_DEFECT / NOT_RUN`. This is a suspected source defect classification proposal, not an acceptance proposal. The test was not run and its predicted postimage is not reported as an observed failure.

## Exact witness and invariant conflict

- Test revision: `839f651c7ce39d6ff3f41beb96dd2e349ef0c385`
- Path: `test/runtime_audit_t01c_m02_w2_incomplete_bootstrap_retry_test.dart`
- Selector: `AUD-T01C-M02-W2-AUX-061-FA-01 failed session invalidation leaves durable flags split`
- Candidate lines: `191-255`
- Full-file SHA-256: `ca3842b58d9e5a5a40a62c3cf24a761700546b93977fcbb0c33d9efd22a20f76`
- Fixture: validated phase-5 SQLite file with an incomplete Direct client bootstrap and a remembered local owner session (`active_user_v1 = ownerId`, `remember_login_v1 = true`). A SQLite trigger rejects the second settings write for `remember_login_v1`.
- Indexed source route: `lib/data/app_store_startup_migrations.dart:55-69` clears in-memory `_activeUser` and `_rememberLogin`, then awaits separate writes of `active_user_v1` and `remember_login_v1`; no shared transaction or compensation is visible in this route.
- Independently derived assertions: the unrun candidate expects runtime active user `null` and remember flag `false`; direct reads of both `settings` and `local_key_values` predict the first flag empty and the second flag still `true`. It also asserts unchanged counts for `sync_events`, `pending_sync_changes`, and `sync_queue`.

The deterministic injected second-write failure is expected to leave one of two state-clearing writes durable and the other unchanged. That conflicts with an atomic clear invariant and is sufficient to route the key to suspected implementation defect review. It does not prove how production behaves because the test has not run.

## Small evidence improvement

The prior witness already read all four durable key rows and the runtime flags. This revision adds a direct pre/post `sync_queue` count alongside the existing event and pending-change counts, completing the indexed side-effect inventory for this local startup operation. No production source or central ledger changed.

**Future remediation dependency:** authorize a production-level transaction or recoverable all-or-nothing clearing mechanism for the two session flags; T01c authority permits evidence and future-fix planning only. `AUX-061.sync` remains separately unresolved because the startup route has no sync owner or payload/receiver contract.
