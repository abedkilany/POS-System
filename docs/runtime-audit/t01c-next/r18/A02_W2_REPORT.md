# R18-A02 worker 2 evidence review

Base: `4efb5d6db6d6b91571378a6703e3dc9b7edb3f9e`
Branch: `audit/t01c/r18/a02`
Worker/model: worker 2, `gpt-6-luna`, High
Execution: `NOT_RUN` for every item. No test, Analyzer, Build, app, or Actions command was run. No shared owner file or central ledger was edited.

## Ownership and review boundary

The assigned keys include subscriber admin routes and supplier Direct-sync behavior. `R17_SHARED_FILE_OWNERSHIP.csv` assigns `lib/app_split_02.dart` to A06-W1 and the R17 review explicitly assigns `lib/features/suppliers/suppliers_page.dart` to A01-W2. This worker did not edit either file. No source or test edits were needed to make the existing gaps more precise; an unrun test or a mock-only boundary cannot settle backend persistence/ambiguity, process restart, or a business replay contract. The existing R17 test evidence below is reviewed as source only, not represented as executed.

## Per-key disposition

| Key | Before / proposed | Evidence reviewed | Remaining gap and next owner action |
|---|---|---|---|
| `AUX-021.failure_atomicity` | PARTIAL → PARTIAL | `test/runtime_audit_a07_w1_aux021_failure_atomicity_test.dart`, selector `thrown subscriber update keeps the draft and unlocks retry`; page request/failure path `lib/features/admin/admin_subscribers_page_split_01.dart:370-399`. | UI draft is retained on a thrown transport error; server may have committed before the transport failed. Requires a controlled server receipt/readback or an explicit ambiguous-commit contract. Keep open. |
| `AUX-021.retry_idempotency` | PARTIAL → OWNER_DECISION | `test/runtime_audit_a07_w1_aux021_retry_idempotency_test.mjs`, selector `R17-A07-W1-04 identical subscriber update replay repeats all three writes`; service request has no stable request identity at `lib/core/services/account_auth_service.dart:587-625`; server edit issues multiple independent row updates at `server_api/admin/subscribers.js:180-210`. | Decide whether an identical subscriber update replay is guaranteed deduplicated, treated as a new update, or merely convergent. If dedupe is required, define the stable key, payload mismatch behavior, and timestamp/update-event semantics before implementation. No behavior was invented. |
| `AUX-021.concurrency` | PARTIAL → PARTIAL | `test/runtime_audit_a07_w1_aux021_concurrency_test.dart`, selector `overlapping subscriber saves issue one PATCH and unlock after failure`; page save handler at `lib/features/admin/admin_subscribers_page_split_01.dart:360-400`. | Existing UI single-flight guard covers duplicate taps at this page boundary. It does not prove backend serialization, durable state, or two independent clients. Need service-side overlapping request and durable readback witness. |
| `AUX-021.restart` | PARTIAL → ENVIRONMENT | `test/runtime_audit_a07_w1_aux021_restart_test.dart`; page remount and service fixture coverage are narrower than a process/service restart. | No real control-plane service/database restart was observed. Add an isolated durable control-plane fixture and reopen from a fresh service/process, or retain this as environment-gated. |
| `AUX-022.physical_reads_writes` | PARTIAL → PARTIAL | `test/runtime_audit_r17_a07_w2_02_subscriber_delete_physical_io_test.mjs`, selector `subscriber DELETE reads the target and writes only its mapped deletion rows`; handler `server_api/admin/subscribers.js:214-240`. | This maps SQL effects through a handler recorder; it does not prove live database effects, constraints, or cascade/durable semantics. Need isolated PostgreSQL readback for exact dependent-row effects. |
| `AUX-022.retry_idempotency` | PARTIAL → PARTIAL | `test/runtime_audit_r17_a07_w2_04_subscriber_delete_replay_test.mjs`, selector `replaying the same subscriber DELETE finds no target after the first removal`; delete handler checks target before issuing mapped deletes (`server_api/admin/subscribers.js:217-240`). | A second request after successful deletion returns 404, but an ambiguous first response does not establish the caller's outcome or all dependent writes. Keep scoped. |
| `AUX-022.restart` | PARTIAL → ENVIRONMENT | `test/runtime_audit_r17_a07_w2_03_subscriber_delete_restart_test.mjs`, selector `subscriber deletion remains absent when a fresh process reopens the database`. | The witness is gated on `R17_TEST_DATABASE_URL`, unavailable per R17 handover, and remains unrun. No runtime claim. |
| `AUX-023.physical_reads_writes` | PARTIAL → PARTIAL | `test/runtime_audit_r17_a07_w2_06_password_reset_physical_io_test.mjs`, selector `password reset reads the target and records the grant through the atomic SQL write`; `server_api/admin/password-reset.js:75-111`. | The handler maps an atomic CTE write and returns a code, but only a live isolated DB can verify durable grant/hash/active-grant effects. Keep execution/environment gate open. |
| `AUX-023.retry_idempotency` | PARTIAL → OWNER_DECISION | `test/runtime_audit_r17_a07_w2_07_password_reset_replay_test.mjs`, selector `replayed reset request replaces the prior grant and returns a new code`; caller `lib/core/services/account_auth_service.dart:628-648`; handler generates a fresh code and grant ID per POST and expires prior active grants (`server_api/admin/password-reset.js:88-101`). | A replay creates a replacement grant and returns a different code. Owner must choose stable retry replay versus intentional new reset issuance (including caller-visible handling of a lost response); do not infer either semantic. |
| `AUX-030.retry_idempotency` | MISSING → OWNER_DECISION | `lib/features/suppliers/suppliers_page.dart:545-612`; R17 supplier witness `test/runtime_audit_w08_supplier_behavior_test.dart`, selector `AUD-T01C-W08-SUP002-SYNC supplier edit records one update payload`. | Source and route are A01-W2 owned. Coordinate with A01-W2 on stable operation identity and the meaning of update/sync events for same-intent retry; request an exact Direct-mode page/queue witness. No edits made. |
| `AUX-030.concurrency` | MISSING → BLOCKED | Supplier save/trace route `lib/features/suppliers/suppliers_page.dart:545-612`; A01 ownership is recorded in routing. | A01-W2 owns implementation. Request overlapping save evidence that correlates each operation to its own sync trace and observes both durable outcomes; do not add a competing writer here. |
| `AUX-030.failure_atomicity` | MISSING → BLOCKED | Supplier save is routed through the owner-controlled `lib/features/suppliers/suppliers_page.dart`; R17 requested durable/memory/queue preimage evidence. | A01-W2 owns the page. Request injected handled failure with pre/post durable supplier, in-memory state, and sync-queue observations. No page mutation from this worker. |
| `AUX-030.restart` | MISSING → BLOCKED | R17 requested Direct-mode page/trace and queue evidence; supplier source is A01-W2 owned. | A01-W2 must supply fresh AppStore/process reopen evidence for the Direct-mode route and queue outcome. Existing AppStore-only coverage does not establish this route. |

## Source fingerprints at review

SHA-256 (tracked source at the requested base):

- `lib/features/admin/admin_subscribers_page_split_01.dart`: `a0cfeb59d7f27d437d5204bc2208f74d47477f215fddd196d1b10fc9d8ba6407`
- `lib/core/services/account_auth_service.dart`: `96c1177d4dc8de624e91f47004d2157352f15739b6d76ce84ecc543d2cec28c5`
- `server_api/admin/subscribers.js`: `a423f42a93586ea0318ee56a3aa2a92d65baa47b39b7e8dbb8fa522365ed9f51`
- `server_api/admin/password-reset.js`: `c93b8c399e2f2da9308503e4b06e142f0cbca187a9710aaae9af0fb3b3c5c3b8`
- `lib/features/suppliers/suppliers_page.dart`: `e47d228cccaddaf0e0d88ba11c48c7ef76c6486ba72ad4f625099bfe1530ddbe`

This is a worker evidence review, not central acceptance. All listed tests remain `NOT_RUN`; central triage remains authoritative until its reviewer reconciles these exact axes.
