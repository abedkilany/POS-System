# M02-W3 grouped functional decisions — 2026-12-26

Static review only. No test, analyzer, build, app, service, or Actions execution was performed. All affected execution states remain `NOT_RUN`; the status/category proposals below do not claim central acceptance.

## Owner decisions requested

### 1. Replay contract for profile and bootstrap writes

**Affected keys:** `SET-002.retry_idempotency`, `SET-005.retry_idempotency`, `SET-008.retry_idempotency`, `SEC-001.retry_idempotency`.

**Evidence:** The central gap triage records that equal profile values do not expose a caller request identity that can distinguish a retry from a new write, and leaves timestamps, versions, and duplicate sync-event semantics unspecified. The bootstrap row records that a repeated initial-admin request is rejected after a user exists, with no accepted replay identity or same-result contract. Existing settings witnesses cover profile persistence and failure/concurrency behavior, not retry intent identity or all retry side effects. `SEC-001` needs durable identity/user cardinality and an approved same-result contract.

**Question:** For an exact repeat of a profile-setting or initial-admin request, should the system (A) treat it as a new write, advancing any applicable version/timestamp and emitting another event; (B) deduplicate by a caller-stable request identity and return the original result without new effects; or (C) reject repeats? Please define the identity lifetime and whether initial identity creation follows a separate rule.

**Recommendation:** Choose B for retryable profile writes only if a caller-stable identity can be retained across transport retries; define bootstrap separately because it creates the first local principal and may need a distinct replay boundary. Until specified, leave these four keys open and do not assert exactly-once effects.

**Impact:** Defines whether a repeat can mutate versions/timestamps, create duplicate outbox events, or return a previous bootstrap result. It determines the oracle and durable assertions needed for each key.

### 2. Replay contract for inventory mutations

**Affected keys:** `INV-006.retry_idempotency`, `INV-008.retry_idempotency`, `INV-009.retry_idempotency`.

**Evidence:** The gap triage records that waste commands mint time-derived operation IDs; repeated batch-status updates increment version and append same-status events; and expiry adjustment creates a fresh time-derived idempotency key per call. Existing evidence therefore distinguishes repeated API calls from replay of one request, but does not establish the intended retry boundary. The W3 review `SEC-013-and-INV-009-replay-review.md` also notes the same-input expiry candidate's distinct movements and that adding a second equivalent test would duplicate the candidate.

**Question:** Should an identical inventory command without an explicit stable request ID be treated as a new intentional mutation, rejected as ambiguous, or deduplicated? If deduplicated, which operation identity is durable across retries and what result should the retry return?

**Recommendation:** Require an explicit stable request identity for retry deduplication; keep commands without one as separate intentional operations. Specify the contract before treating repeated status, waste, or expiry calls as a correctness failure.

**Impact:** Controls stock movement cardinality, batch versions, audit/outbox event counts, and whether caller retries can safely recover after a lost response.

### 3. Replay contract for security-role writes

**Affected keys:** `SEC-007.retry_idempotency`, `SEC-008.retry_idempotency`.

**Evidence:** The central triage states that an exact repeated role create leaves one durable role but emits create then update events, while an exact repeated role edit emits two update events. Neither API exposes a caller replay token or a dedupe rule. Existing witnesses establish resulting local role state, not approved retry semantics for the outbox.

**Question:** Should repeated role create/edit requests with the same payload be treated as a new update (with another outbox event), deduplicated by stable caller request identity, or rejected? Should role-create replay return the original role identity?

**Recommendation:** Use stable caller request identity for retries and return the original role identity; preserve separately submitted intentional edits as new events.

**Impact:** Sets the expected number and type of role sync events and whether a retried create may create a second role identity.

### 4. Manufacturing start request identity

**Affected key:** `MFG-005.retry_idempotency`.

**Evidence:** The central triage notes unsupported equality probes were removed because separate valid manufacturing starts may have identical fields; the current API has no accepted request-identity contract. The aggregated `evidence.json` on the W3 branch names `test/runtime_audit_t01c_m02_w3_manufacturing_start_concurrency_test.dart`, but that path is absent from both the pinned W3 tree and reachable history. The present `test/runtime_audit_w13_manufacturing_test.dart:674-758` covers valid start and injected persistence failure, not overlapping starts or replay. Therefore there is no valid W3 concurrency witness to use for this question.

**Question:** What identifies a repeated manufacturing start: an explicit caller-supplied request ID, a dispatch/session identity, or a documented rule that each invocation is a new order? If request IDs are used, how long are they retained and what is replayed to the caller?

**Recommendation:** Add a stable request ID at the dispatch boundary if retry deduplication is required; do not infer duplicate intent from equal quantities or notes.

**Impact:** Determines order cardinality and downstream stock, production, and sync effects during retry after an uncertain response.

### 5. Sync representation of inventory classification migration

**Affected key:** `AUX-064.sync`.

**Evidence:** The central triage says the migration moves inventory-classification value between accounts, while the source links do not define whether the normative sync representation is an accounting snapshot, a delta, or another operation. Existing source references alone do not establish which representation a receiver must apply.

**Question:** Which sync representation is authoritative for the classification migration: a complete accounting snapshot, a delta, or a dedicated migration operation? What receiver-side postcondition and acknowledgement must be observed?

**Recommendation:** Prefer a dedicated operation or an explicitly versioned snapshot contract that names both source and destination accounts and the effective amount; avoid guessing from a generic journal delta.

**Impact:** Determines the expected serialized payload, receiver state, and the focused sync witness for this key.

## Disposition

These are grouped owner questions, not resolutions. Keep all listed keys open in their existing central `after_status` and `category`; do not claim a new pass or acceptance until the owner answers and the required behavior is independently evidenced. No production change is proposed here.

## Evidence anchors inspected

Central statuses and reason codes are from reconciliation commit `78c54d9de4556c1e0d3ec93216329c5f79d5f00e`, `docs/runtime-audit/t01c-next/gap-triage.csv` and `requirements.csv` (the 11 exact rows). The production-source snapshot is `02b8cef554d2caf26b485b6813e366963d97ee49`; candidate test source is the existing W3 head `082a41fd48e8ee83d85051bbe3a3e0b623811aa3`.

| Keys | Direct source / candidate evidence | Static finding supporting the question |
|---|---|---|
| `SET-002.retry_idempotency`, `SET-005.retry_idempotency`, `SET-008.retry_idempotency` | Production: `lib/features/settings/settings_page_financial_actions.dart:22-574`; central triage also links Issue #15 comment `7769254353`. | The profile editor is an ordinary save workflow; central triage explicitly says no request identity is exposed to determine repeat effects on timestamps, versions, or sync events. |
| `SEC-001.retry_idempotency` | Production: `lib/data/app_store_access_auth.dart:268-295`; default role bootstrap: `lib/data/app_store_identity_users.dart:642-666`. | Initial identity sets Host identity, appends/updates the administrator and active user, then persists role/user state; no accepted stable replay identity is recorded in the central row. |
| `SEC-007.retry_idempotency`, `SEC-008.retry_idempotency` | Candidate: `test/runtime_audit_t01c_m02_w3_role_replay_test.dart:16-75,78-120`; owner route: `lib/data/app_store_identity_users_authentication.dart:392` and `lib/data/app_store_domains_security.dart:255-256`. | The unrun candidate observes one role with create+update events after repeated exact create and two update events after repeated exact edit. It establishes local side effects only, not approved replay semantics. |
| `INV-006.retry_idempotency` | Production: `lib/data/app_store_inventory_adjustments_waste.dart:347-388`; issue #15 comment `7769172706`; central gap row. | Waste creates a new time-derived operation ID for each invocation, so equal payload fields alone cannot identify a retry. |
| `INV-008.retry_idempotency` | Candidate: `test/runtime_audit_t01c_m02_w3_expiry_status_retry_test.dart:12-70`; owner forwarding route: `lib/data/app_store_inventory_count_reversal_batches.dart:286`. | The unrun candidate observes +2 batch versions and two same-status sync events for two identical `blocked` calls. It does not decide whether they are intentional writes or a retry. |
| `INV-009.retry_idempotency` | Production: `lib/data/app_store_inventory_count_reversal_batches.dart:366-406`; candidate: `test/runtime_audit_w11_stock_expiry_test.dart:1408-1497`; further duplicate-test review: `SEC-013-and-INV-009-replay-review.md`. | The unrun W3 candidate creates distinct operation/movement IDs for equal inputs. A second test duplicating this candidate is not warranted; request identity remains unspecified. |
| `MFG-005.retry_idempotency` | Production: `lib/data/app_store_manufacturing_order_lifecycle.dart:91-160`; owner route: `lib/data/app_store_domains_inventory.dart:249-258`; present start witness: `test/runtime_audit_w13_manufacturing_test.dart:674-758`. | The API takes BOM, quantity, warehouses, and notes but no request ID; order ID is generated from current time. The present start witness does not exercise overlap/replay. Equal fields are insufficient to distinguish a retry from a separate order. The aggregated W3 `evidence.json` contains a dangling, missing test path; no test is claimed for this key. |
| `AUX-064.sync` | Production anchors: `lib/data/app_store_startup_migrations.dart:111-135`; `lib/core/services/accounting_service_inventory_setup.dart:279-386`; central triage also links Issue #15 comment `7774058149`. | Startup migration conservatively reclassifies inventory accounts and may defer on valuation mismatch; those source paths do not establish a normative receiver payload or ACK contract. |

No candidate listed above was run. All evidence is static and candidate observations remain unverified at runtime.
