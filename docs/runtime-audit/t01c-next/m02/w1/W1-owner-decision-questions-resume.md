# M02-W1 owner decision questions (resume)

**Scope:** the seven remaining W1 FUNCTIONAL_DECISION rows in the Issue #17 allocation, grouped into four concise owner decisions. This records the missing policy needed to define behavioral oracles; it does not change central statuses or claim test execution. `execution=NOT_RUN` for every row.

## 1. Store-profile replay boundary

**Affected keys:** `SET-003.retry_idempotency`, `SET-006.retry_idempotency`, `SET-020.retry_idempotency`.

**Question:** When the same profile update is submitted again after a timeout or ambiguous response, what identifies it as a retry, and what must happen to profile values, timestamps/versions, and sync-event history? Should an identical profile payload be treated as a no-op, or can it represent a new intentional update? Please define initial identity creation separately from updates.

**Options:** (A) introduce a stable request identity and return the first result without duplicate effects on replay; (B) define value-based no-op behavior, including exact timestamp/version/event rules; or (C) treat each call as a distinct update and specify the intended repeated effects.

**Recommendation:** Prefer an explicit request identity for retry detection, with a separately stated rule for intentionally repeated updates. Payload equality alone cannot distinguish those intents.

**Impact:** The selected rule determines whether the existing repeated-payload candidate can serve as a witness and what durable profile plus sync rows it must assert. Until selected, preserve all three rows as `BLOCKED / NOT_RUN`.

**Evidence:** `blockers/SET-profile-replay-contract.json`; `SET-003-failure-atomicity-review.json` source references `lib/data/app_store_persistence_sync_core_maintenance.dart:343-360` and `lib/data/app_store_persistence_sync_core_dirty_writes.dart:438-473`; central pinned triage at `78c54d9de4556c1e0d3ec93216329c5f79d5f00e`.

## 2. User-creation replay identity

**Affected key:** `SEC-004.retry_idempotency`.

**Question:** What should happen when an identical explicit-ID user creation is submitted a second time after an ambiguous result? Is there a stable request ID that distinguishes a replay from a deliberate credential/profile update, and should replay return the original result, reject, or perform an update?

**Options:** (A) add a request identity and deduplicate replays; (B) define the repeated explicit-ID call as a credential/profile update and specify its audit and sync semantics; or (C) reject repeated creates with an already-existing ID.

**Recommendation:** Use an explicit request identity for retries and keep deliberate updates as a separately named operation. The source currently rehashes a password with fresh salt and emits fresh sync/audit mutations on the repeated call, so matching fields do not establish idempotency.

**Impact:** This decision controls the replay fixture and expected owner, credential, audit, sync-event, and pending-sync postimages. Keep `BLOCKED / NOT_RUN` pending the contract.

**Evidence:** `candidates.json` entry for `SEC-004.retry_idempotency`; `dispositions.json` source references `lib/data/app_store_identity_users_credentials_persistence.dart:88-90,115-120,145-179`; central pinned triage at `78c54d9de4556c1e0d3ec93216329c5f79d5f00e`.

## 3. Bill-of-materials creation replay identity

**Affected key:** `MFG-001.retry_idempotency`.

**Question:** How is a retry of BOM creation distinguished from a second intentional BOM when name, output product/quantity, component products/quantities, and notes are identical? Should the caller provide a stable request identity, or should the API define another dispatch boundary?

**Options:** (A) caller supplies an operation ID and replay returns the original BOM without another row or create event; (B) every call represents a new BOM and callers must not retry an ambiguous result without an operation ID; or (C) define another explicit boundary and expected duplicate behavior. Content-based deduplication would conflate an intentional second BOM with a retry.

**Recommendation:** Add or identify a stable request identity before deduplicating. Equal BOM fields can describe separately intended recipes and do not identify one retried request.

**Impact:** The answer determines BOM row and component-line cardinality, returned BOM identity, inventory/account reconciliation side effects, and `bill_of_materials` create-event cardinality for a replay witness. Keep `BLOCKED / NOT_RUN` until resolved.

**Evidence:** `MFG-001-retry-identity-review.json`; indexed UI call `lib/features/inventory/manufacturing_page_methods_02.dart:291-305`; owner implementation `lib/data/app_store_manufacturing.dart:348-445`; existing single-create witness `test/runtime_audit_t01c_m02_w1_manufacturing_bom_test.dart:51-110`. The central row is `Create bill of materials`, `BLOCKED / MANUFACTURING_REQUEST_IDENTITY`, in reconciliation `bdc5016d2a7b0d2ca4bc3f6ee958440aebfc8bf1`.

## 4. Post-commit startup conversion recovery

**Affected keys:** `AUX-063.reversal`, `AUX-072.reversal`.

**Question:** If a completed Phase 4 cutover or legacy stock backfill is later found invalid, is post-commit reversal supported? If so, which rows and locks are restored or compensated, how is audit history preserved, and how does startup behave during recovery? If not, what supported recovery process replaces reversal?

**Options:** (A) disallow post-commit reversal and document a forward-only repair process; (B) support an explicit audited compensating operation with owner-defined inventory, cost, and metadata rules; or (C) allow reversal only before an owner-defined cutover boundary.

**Recommendation:** Keep conversion forward-only until a specific audited compensation contract is approved. A failed-transaction retry is not post-commit reversal, and neither operation currently exposes a source-defined inverse contract.

**Impact:** The answer defines the required post-commit witness and recovery prerequisites for both conversion paths. Keep both rows open (`AUX-063.reversal` `MISSING`, `AUX-072.reversal` `BLOCKED`; both `NOT_RUN`).

**Evidence:** `AUX-063-reversal-independent-blocker.json` and `AUX-072-startup-witness-review.json`; Phase 4 source refs `lib/data/app_store_startup_migrations.dart:73-104` and `lib/core/services/unified_batch_phase4_closure_service.dart:46-145`; central pinned triage at `78c54d9de4556c1e0d3ec93216329c5f79d5f00e`.

## Disposition

No central-ledger changes or worker acceptance claims are proposed. These five rows remain blocked pending owner answers. The remaining W1 implementation-defect and environment rows are separately constrained by Issue #17: no production edits or runtime execution are authorized, so they remain source-backed hypotheses or environment gaps with `NOT_RUN` evidence.
