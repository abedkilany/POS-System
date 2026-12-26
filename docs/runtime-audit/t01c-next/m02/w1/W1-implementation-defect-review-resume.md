# M02-W1 implementation-defect hypotheses and future checks

These four W1 rows are source-backed implementation-defect hypotheses, not observed runtime failures. The source and witness candidates were reviewed from existing artifacts only. All proposed checks remain `NOT_RUN`; no application or test code was changed.

## `SEC-003.failure_atomicity` — local logout split

- **Current disposition:** `PARTIAL / IMPLEMENTATION_DEFECT`, `NOT_RUN`.
- **Source/dataflow:** `lib/data/app_store_identity_users_authentication.dart:219-237` clears cached session fields before separately awaiting persistence of `active_user_v1` and `remember_login_v1`. The first write can fail while both durable keys remain at their preimages; the second can fail after the active-user key has already cleared.
- **Invariant to define:** after a failed local logout, the in-memory session and both durable session keys must match one complete pre-logout or post-logout state, not a mixed state.
- **Minimal fix direction:** persist the paired durable keys in one transaction and publish the cached logged-out state only after commit, or explicitly implement an owner-approved recovery step that converges all three values.
- **Focused future witness:** through the public logout path, inject failure at each scalar-write boundary; compare cache plus both raw SQLite values before reload and after a fresh AppStore initialization. Assert the approved complete state and remote-call behavior separately.
- **Existing evidence:** `SEC-003-failure-atomicity-review.json` describes both failure splits and the unresolved logout recovery policy. It does not establish observed execution.

## `SEC-010.failure_atomicity` — local credential cache/durable split

- **Current disposition:** `PARTIAL / IMPLEMENTATION_DEFECT`, `NOT_RUN`.
- **Source/dataflow:** `lib/data/app_store_identity_users_authentication.dart:332-351` replaces the cached owner credential before `_saveRolesAndUsers`; the typed row writer path is `lib/data/app_store_identity_users.dart:631-640` and `lib/core/storage/sqlite/business_sqlite_store_impl.dart:160-174`.
- **Invariant to define:** for the local credential write, cache and durable owner row must not disagree after a failed save. The remote confirmation/local commit boundary is a separate distributed-contract question and remains unresolved.
- **Minimal fix direction:** stage the new owner value, commit the durable row, and update the cache only after success, or restore the full prior cached owner when persistence fails. Keep remote compensation semantics separate.
- **Focused future witness:** drive the real local reset owner route with a durable SQLite abort at `app_users`; compare cached hash/timestamp, direct durable row, sync/outbox state, and fresh reload. Add a separate integration seam only after the owner resolves remote/local failure behavior.
- **Existing evidence:** `SEC-010-failure-atomicity-review.json` reports a candidate for cache/durable mismatch and reload convergence, but notes sync effects and the complete support-server route are not covered.

## `BAR-003.failure_atomicity` — per-product barcode batch split

- **Current disposition:** `PARTIAL / IMPLEMENTATION_DEFECT`, `NOT_RUN`.
- **Source/dataflow:** `lib/features/barcode/barcode_labels_page.dart:138-159` awaits one `addOrUpdateProduct` per product; `lib/data/app_store_catalog_parties_expenses.dart:78-174` mutates cache/outbox before the individual durable save. No batch transaction is exposed by the reviewed route.
- **Invariant to define:** if the indexed action promises atomic batch completion, either all selected barcodes and corresponding sync events persist or none do. If partial completion is intended, define the surfaced result and retry behavior before writing a pass oracle.
- **Minimal fix direction:** stage all row and sync mutations, then commit them in a single store transaction; publish staged cache/outbox changes only after commit. Otherwise return a precise partial-result contract and stable retry identity.
- **Focused future witness:** invoke the confirmation route for at least two products; abort the second durable write; inspect each cached product, raw SQLite barcode, and durable/in-memory sync event. Assert all-or-none or the owner-approved partial result, then exercise the documented retry/reload outcome.
- **Existing evidence:** `BAR-003-failure-atomicity-review.json` describes first-row persistence, second-row cache/durable divergence, event mismatch, and later reload repair in an unexecuted candidate.

## `INV-013.failure_atomicity` — inventory-count cache/durable split

- **Current disposition:** `PARTIAL / IMPLEMENTATION_DEFECT`, `NOT_RUN`.
- **Source/dataflow:** `lib/data/app_store_inventory.dart:67-110` replaces the cached session/line and remembers dirty state before `_saveDirty`. `lib/core/storage/sqlite/business_sqlite_store_domain_upserts.dart:394-447` performs the parent upsert before replacing child lines.
- **Invariant to define:** if line persistence fails, the in-memory session and durable parent/child representation must remain at one coherent preimage or reach an explicitly approved complete postimage.
- **Minimal fix direction:** keep a staged session copy and persist parent plus child lines atomically before swapping the cache; if the current storage seam cannot transact both, add a narrow repository transaction for this operation.
- **Focused future witness:** seed an existing count, inject aborts once at the parent upsert and once during child-line replacement, and compare cache, parent row, child rows, pending sync effects, and fresh reload at each boundary.
- **Existing evidence:** `INV-013-failure-atomicity-review.json` covers an unexecuted parent-upsert failure candidate only; it explicitly leaves child-replacement failure and recovery behavior unproven.

## Manager review note

All four statuses remain open. These are proposed invariants and narrowly scoped fix/test directions for later authorization; they are not implementation changes, test results, central acceptance, or permission to run tests. The manager/architect should retain the unresolved evidence gaps and decide whether to authorize any production remediation in a separate phase.
