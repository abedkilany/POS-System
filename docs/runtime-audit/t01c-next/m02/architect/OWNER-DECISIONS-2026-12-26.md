# M02 owner decisions — consolidated packet

**For central owner/architect review.** This packet consolidates the 26 `FUNCTIONAL_DECISION` keys in the pinned M02 allocation into seven related questions. It records source behavior and options without selecting policy. No test/runtime execution or status change is claimed; all affected keys remain `NOT_RUN`.

## 1. Settings and initial-identity replay semantics

**Affected keys (13):** `SET-001.retry_idempotency`, `SET-002.retry_idempotency`, `SET-003.retry_idempotency`, `SET-004.retry_idempotency`, `SET-005.retry_idempotency`, `SET-006.retry_idempotency`, `SET-007.retry_idempotency`, `SET-008.retry_idempotency`, `SET-012.retry_idempotency`, `SET-014.retry_idempotency`, `SET-015.retry_idempotency`, `SET-020.retry_idempotency`, `SET-022.retry_idempotency`.

**Question:** For a settings save repeated after an ambiguous response, what stable identity determines that the second call is a retry? What should happen to profile values, timestamps/versions, sync history, and the return value? Separately, should `SET-001` initial identity bootstrap return its first result, reject once identity exists, or follow another contract?

**Current behavior/evidence:** `updateStoreProfile` mutates the cached profile, records a new `store_profile` update and persists on each call (`lib/data/app_store_persistence_sync_core_maintenance.dart:343-357`). Existing W2 same-payload candidates observe two events, with no stable request identity at the owner boundary. The SET-001 bootstrap row is a separate local-initialization path; no standalone user action is established. Detailed evidence is in W1 `W1-owner-decision-questions-resume.md`, W2 `decision-questions.md`, and W3 `DECISION-QUESTIONS-2026-12-26.md`.

**Options:** (A) propagate a stable caller operation ID through retries and deduplicate only matching IDs; (B) define every method call as a distinct save and document repeated timestamp/version/event effects; (C) treat normalized equal values as a no-op and specify exactly which fields/events do not change. Define initial identity creation separately.

**Recommendation:** Prefer an explicit operation ID for retry detection, preserving distinct intentional saves with a new ID. Payload equality alone does not distinguish those intents.

**Impact:** Determines the correct replay oracle and durable profile/outbox assertions for 13 settings keys; SET-001 additionally needs initial principal/identity cardinality and bootstrap result semantics.

## 2. User and role creation/edit replay semantics

**Affected keys (4):** `SEC-001.retry_idempotency`, `SEC-004.retry_idempotency`, `SEC-007.retry_idempotency`, `SEC-008.retry_idempotency`.

**Question:** When an ambiguous create/edit is submitted again, does the owner operation receive a stable request ID? For initial admin, user create, role create and role edit, should replay return the original result, reject, or create a deliberate new update/event?

**Current behavior/evidence:** Repeated explicit-ID user creation can rehash credentials and emit new audit/sync effects (`lib/data/app_store_identity_users_credentials_persistence.dart:88-179`). Role create replay leaves one role but emits create then update; repeated edit emits another update event (`test/runtime_audit_t01c_m02_w3_role_replay_test.dart:16-120`, unrun). `SEC-001` is initial-admin/bootstrap behavior (`lib/data/app_store_access_auth.dart:268-295`), which is distinct from ordinary user creation.

**Options:** (A) stable operation ID and replay returns the original role/user result without a second mutation; (B) reject duplicate creates with an existing explicit ID and treat edits as separate operations; (C) treat every invocation as a new update and define audit/event behavior.

**Recommendation:** Use stable request IDs for retries and keep deliberate edits as distinct operations; define bootstrap replay separately.

**Impact:** Sets user/role identity cardinality, credential hash, audit rows, and sync/pending-event assertions.

## 3. Manufacturing create-operation identity

**Affected keys (2):** `MFG-001.retry_idempotency`, `MFG-005.retry_idempotency`.

**Question:** How should retries be identified separately for BOM creation and manufacturing-order start? If a caller resubmits an identical BOM or identical order after an uncertain result, should it return the first created identity, reject, or create another object?

**Current behavior/evidence:** `MFG-001` is **Create bill of materials**: `createBillOfMaterials` generates a fresh timestamp-based `*-bom` ID and records a create event per call (`lib/data/app_store_manufacturing.dart:348-430`); the indexed UI calls it at `lib/features/inventory/manufacturing_page_methods_02.dart:291-305`. `MFG-005` is **Start manufacturing order**: `startManufacturingOrder` generates a time-based order ID/number and records a create event (`lib/data/app_store_manufacturing_order_lifecycle.dart:91-173`); its UI call is at `manufacturing_page_methods_02.dart:493-506`. Neither route accepts a retry identity.

**Options:** (A) caller supplies a stable request ID and replay returns the original BOM/order; (B) every call is a new creation and retrying without a request ID is unsupported; (C) define a distinct dispatch/session identity with explicit retention and replay result.

**Recommendation:** Require a stable operation identity before deduplicating. Equal BOM/order fields are valid for distinct creations.

**Impact:** Determines BOM/order cardinality, generated IDs/numbers, and create sync effects; start-order and BOM creation remain separate business operations.

## 4. Inventory mutation replay identity

**Affected keys (3):** `INV-006.retry_idempotency`, `INV-008.retry_idempotency`, `INV-009.retry_idempotency`.

**Question:** For waste/loss, expiry-batch status, and expiry-stock adjustment, what identifies a retry after an uncertain result? Should a repeat without a stable ID be a new mutation, be rejected, or be deduplicated?

**Current behavior/evidence:** Waste mints time-derived operation IDs (`lib/data/app_store_inventory_adjustments_waste.dart:347-388`); repeated batch-status calls increment version and append events; expiry adjustment creates a new operation/movement identity for equal inputs (`lib/data/app_store_inventory_count_reversal_batches.dart:286,366-406`). Existing witnesses are unrun and demonstrate source behavior only; see W3 `DECISION-QUESTIONS-2026-12-26.md` and `SEC-013-and-INV-009-replay-review.md`.

**Options:** (A) stable caller request ID with one stock/batch effect and the original result on replay; (B) each call is a distinct inventory action; (C) reject ambiguous repeats and require caller confirmation.

**Recommendation:** Use stable request identity for safe retries and retain distinct effects for separately submitted operations.

**Impact:** Defines stock movement cardinality, batch version/history, expiry adjustment, and sync/outbox postimages.

## 5. Post-commit startup-conversion reversal

**Affected keys (2):** `AUX-063.reversal`, `AUX-072.reversal`.

**Question:** If a completed Phase 4 cutover or legacy-stock backfill is later found invalid, is post-commit reversal supported? If so, which inventory/cost/metadata preimages are restored or compensated, and what startup state is exposed during recovery?

**Current behavior/evidence:** The startup paths invoke conversion/backfill and set completion or blocked markers (`lib/data/app_store_startup_migrations.dart:73-104`; `lib/core/services/unified_batch_phase4_closure_service.dart:46-145`). No source-defined inverse contract or attributable post-commit reversal is established. W1 evidence is in `AUX-063-reversal-independent-blocker.json` and `AUX-072-startup-witness-review.json`.

**Options:** (A) forward-only repair process; (B) explicit audited compensating operation with inventory/cost rules; (C) reversal only before an owner-defined cutoff.

**Recommendation:** Treat conversions as forward-only until a compensating contract is approved.

**Impact:** Determines whether reversal is a supported operation, what historical state must be retained, and the required recovery witness.

## 6. Inventory-classification migration sync representation

**Affected key (1):** `AUX-064.sync`.

**Question:** What serialized operation should peers apply for inventory-account classification migration: a complete accounting snapshot, a delta, or a dedicated migration event? What receiver postcondition and acknowledgement are authoritative?

**Current behavior/evidence:** Startup migration reconciles inventory accounts and can defer on valuation mismatch (`lib/data/app_store_startup_migrations.dart:111-135`; `lib/core/services/accounting_service_inventory_setup.dart:279-386`). These paths do not define the normative receiver payload or ACK contract. See W3 `DECISION-QUESTIONS-2026-12-26.md`.

**Options:** (A) full versioned snapshot; (B) delta with identified source/destination accounts and amount; (C) dedicated migration event with explicit effective date/amount.

**Recommendation:** Prefer a dedicated versioned operation or explicitly versioned snapshot naming both accounts and the effective amount; do not infer receiver behavior from a generic journal delta.

**Impact:** Defines payload, ordering, receiver postcondition, and a focused peer witness.

## 7. Suspended-client resume-status permission

**Affected key (1):** `SEC-014.permissions`.

**Question:** Which actor may use “Check resume status” on a suspended client: any local client device before login, an authenticated user, or a specific permission-bearing role? What UI and sync result should a denied actor see?

**Current behavior/evidence:** The suspended-client LoginGate action calls the active sync engine after checking client identity but before an authenticated principal is established (`lib/features/security/login_gate_page.dart:221-235`; `login_gate_page_methods_01.dart:67-92`). The actual controlled peer/action seam remains unavailable in W2 continuation 175.

**Options:** (A) permit a local suspended client to make this recovery/status check before login; (B) require an authenticated session and name the permission; (C) require a separate owner/admin recovery action.

**Recommendation:** Permit only a read-only resume-status request pre-login unless the owner identifies a concrete security rule that requires a principal; specify the denied UI/state for all other actors.

**Impact:** Determines the guard and expected allowed/denied result; transport and persistence axes remain separately blocked until a real peer seam exists.

## Packet disposition

These seven questions cover exactly 26 functional-decision keys: 13 settings/identity, 4 security user/role, 2 manufacturing create, 3 inventory mutation, 2 startup reversal, 1 migration sync, and 1 suspended-client permission. No statuses or central ledger rows are changed. The affected keys remain open until the owner answers and an exact behavioral witness is independently reviewed. Other lane evidence and candidates remain available through the linked W1/W2/W3 decision packets; this is the single consolidated owner packet requested by Issue #17.

