# M02-W2 owner decision questions

These questions consolidate repeated functional blockers from the pinned `gap-triage.csv`. No requirement status or ledger row is changed here.

## Profile update replay boundary

**Owner question:** When the same logical profile update is retried, should the system treat an identical normalized profile as the same operation and avoid a second durable sync effect, or should every call create a new profile event? If intentional repeated same-value saves need to count as distinct operations, should callers supply a stable operation ID to distinguish those from retries?

**Evidence:** `AppStore.updateStoreProfile` updates the cached profile, records a `store_profile` update, and persists dirty state on each call (`lib/data/app_store_persistence_sync_core_maintenance.dart:343-357`). Existing candidates repeat the same requested values and observe two distinct durable events, including print-profile (`test/runtime_audit_t01c_m02_w2_print_settings_retry_test.dart:14-118`), negative-stock (`test/runtime_audit_t01c_m02_w2_negative_stock_replay_failure_test.dart:12-57`), and negative-cash (`test/runtime_audit_t01c_m02_w2_negative_cash_replay_failure_test.dart:14-77`) updates. These are NOT_RUN characterizations. No stable request identity is exposed at the owner boundary.

**Options:**

1. Equal normalized profile values are a replay: do not emit a second event or queue item.
2. Every call is an intentional new save, so duplicate events are expected and replay idempotency is not promised.
3. Add a caller operation ID and deduplicate only matching IDs, preserving distinct intentional saves with identical values.

**Recommendation:** Option 3 if same-value intentional saves have distinct business meaning; otherwise option 1 is the smallest safe replay contract. Document version/timestamp behavior with the chosen policy.

**Impact:** The answer sets the expected behavior for profile-level retry evidence and can change whether duplicate sync history/outbox rows are a defect. Affects `SET-001.retry_idempotency`, `SET-004.retry_idempotency`, `SET-007.retry_idempotency`, `SET-012.retry_idempotency`, `SET-014.retry_idempotency`, `SET-015.retry_idempotency`, and `SET-022.retry_idempotency`. All stay open and NOT_RUN until the contract is recorded and independently reviewed.

## Suspended-client resume action permission

**Owner question:** Which actor may use “Check resume status” on a suspended client: any local client device, an authenticated user, or a specific permission-bearing role? What denied outcome should the UI and sync state expose?

**Evidence:** The button is rendered on the suspended-client login gate and calls the active sync engine after only checking client identity (`lib/features/security/login_gate_page.dart:221-235`; `lib/features/security/login_gate_page_methods_01.dart:67-92`). The recovery path may need to work before login. No approved actor contract or deterministic sync/actor seam exists in the reviewed source. A source-only observation cannot establish that the missing role check is a defect.

**Options:**

1. Permit the local suspended client to check status without a logged-in principal.
2. Require an authenticated session and specify which role or permission grants access.
3. Require an owner/administrator recovery action through a separate approved flow.

**Recommendation:** Option 1 preserves the recovery path unless the owner identifies a security policy requiring a principal; record the allowed actor and explicit response for all others.

**Impact:** Determines whether the action needs a permission check and the expected denied UI/sync behavior. Affects `SEC-014.permissions`; neighboring `SEC-014` transport rows remain separately blocked by the missing controlled transport seam. The row stays open and NOT_RUN until the policy is recorded and independently reviewed.
