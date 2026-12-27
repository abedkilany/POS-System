# M03 R4 Execution Checkpoint

**Protocol:** R10 at `ca70c8a96c23209604fcbdfbe91495d8e868286a`
**Branch:** `audit/t01c/next/arch-m03-r4`
**Base:** `audit/t01c/next/architect-delivery` at `ca70c8a96c23209604fcbdfbe91495d8e868286a`

R10 prohibits running tests, Analyzer, Build, app, or Actions. This checkpoint records source/test declarations only; every execution remains `NOT_RUN`, no requirement is claimed accepted, and the central ledger is unchanged. Application source was not edited.

## Batch 1 — first five IDs

### 1. `AUX-002.failure_atomicity` — PARTIAL

- **Action:** `AUTHOR_OR_EXTEND_SCOPED_WITNESS`; execution `NOT_RUN`.
- **Candidate:** `test/runtime_audit_t01c_m03_w2_update_failure_preserves_previous_test.dart`; selector: AUX-002 failed newer download preserves the prior installer record
- **Source revision:** `5f354fab00ae0865664ef7992747494ecfcec0ba`; candidate SHA-256: `2b37477cf73914ee81acadc46aa0cb32fc4d82b86b7be4ad3de72f0940c771c3`.
- **Review note:** Extended after static comparison with the current updater cleanup transaction: a valid HTTP body with a short declared target size fails after attempt-directory creation; the candidate checks no attempt directory survives, the older installer bytes/path remain, and the failed release has no registered path.

### 2. `AUX-021.restart` — PARTIAL

- **Action:** `AUTHOR_OR_EXTEND_SCOPED_WITNESS`; execution `NOT_RUN`.
- **Candidate:** `test/runtime_audit_t01c_m03_w1_admin_subscriber_edit_behavior_test.dart`; selector: admin subscriber edit sends the scoped update and reloads it
- **Source revision:** `8ce9eec206710712ef905081914fae73e795a2f0`; candidate SHA-256: `c7d3b9908332e242a4e2a94487aa0668b7a1acd6c25c9d458937051defb96c3d`.
- **Review note:** The witness disposes and recreates AdminSubscribersPage and observes the mock API return the updated value. It does not reopen a fresh application process, service, or durable control-plane state. This supports only widget recreation/readback, not the required restart persistence contract. Keep PARTIAL and open; execution remains NOT_RUN.

### 3. `AUX-022.permissions` — PARTIAL

- **Action:** `AUTHOR_OR_EXTEND_SCOPED_WITNESS`; execution `NOT_RUN`.
- **Candidate:** `test/runtime_audit_t01c_m03_w3_admin_subscriber_delete_boundary_test.dart`; selector: M03 subscriber delete returns the endpoint permission denial
- **Source revision:** `874d70dc90f496892a16a8bd68a1812c8f0bbdba`; candidate SHA-256: `465c921da454a28e7aca785fcdce1d4f735c8ba8120ec875c3c3ffc6ff183445`.
- **Review note:** The service forwards the supplied token and returns the mocked endpoint 403 with its message, which characterizes error mapping. It does not create an authenticated restricted actor or prove the endpoint role gate, so authorization remains PARTIAL/open. Execution remains NOT_RUN.

### 4. `AUX-022.physical_reads_writes` — PARTIAL

- **Action:** `AUTHOR_OR_EXTEND_SCOPED_WITNESS`; execution `NOT_RUN`.
- **Candidate:** `test/runtime_audit_t01c_m03_w3_admin_subscriber_delete_physical_reads_test.dart`; selector: M03 subscriber deletion leaves the persisted local admin cache unchanged
- **Source revision:** `874d70dc90f496892a16a8bd68a1812c8f0bbdba`; candidate SHA-256: `629882a885e9bae8853fe2420f1bbf516b88f1cb2acf44394fac9c5bd81a5b9c`.
- **Review note:** The unrun widget witness confirms a DELETE at a mock receiver, then independently queries SQLite and compares the exact persisted AccountAuthCache row before and after. This establishes the client's local cache no-mutation boundary, but the receiving server storage is mocked and not independently read. Keep PARTIAL and open. Execution remains NOT_RUN.

### 5. `AUX-022.restart` — PARTIAL

- **Action:** `AUTHOR_OR_EXTEND_SCOPED_WITNESS`; execution `NOT_RUN`.
- **Candidate:** `test/runtime_audit_t01c_m03_w2_admin_subscriber_delete_restart_test.dart`; selector: M03 confirmed subscriber deletion remains absent after page remount
- **Source revision:** `5f354fab00ae0865664ef7992747494ecfcec0ba`; candidate SHA-256: `5bf4ebc5a359b6582801447a5b49a5520c24d169cf8e3dc1b6876dabbe07551f`.
- **Review note:** The unrun UI witness confirms a server-backed subscriber deletion and remounts the Admin Subscribers page, which issues a fresh GET and shows the subscriber remains absent. This establishes receiver state across a page remount but not a fresh application/service process or local durable-store reopen. Keep PARTIAL and open. Execution remains NOT_RUN.

## Resume point

Batch 1 still has IDs 6–20. The next key is `AUX-025.concurrency`; continue in R10 assignment order, recording a precise source or environment boundary for any item that cannot be strengthened and then move to the next ID. Commit each 5–10 ID slice and keep the ledger and application source unchanged.

## Batch 1 — IDs 6–10


### 6. `AUX-025.concurrency` — PARTIAL

- **Action:** `AUTHOR_OR_EXTEND_SCOPED_WITNESS`; execution `NOT_RUN`.
- **Candidate:** `test/runtime_audit_t01c_m03_w1_auto_direct_sync_concurrency_test.dart`; selector: overlapping automatic Direct starts share one in-flight client bootstrap
- **Source revision:** `8ce9eec206710712ef905081914fae73e795a2f0`; current candidate SHA-256: `2a4f175a65bd43bd8573bdc398d7be37c49ce4b8a230834b08032bfd2adc2247`.
- **Review note:** Extended the overlapping-start witness with a later retry after the injected first ICE bootstrap failure. It asserts one initial request during overlap and a second request after the failed in-flight attempt unwinds; no runtime result is claimed.

### 7. `AUX-025.sync` — PARTIAL

- **Action:** `AUTHOR_OR_EXTEND_SCOPED_WITNESS`; execution `NOT_RUN`.
- **Candidate:** `test/runtime_audit_direct_host_push_acceptance_test.dart`; selector: Direct Host acknowledges an applied Client product command (R41)
- **Source revision:** `ca70c8a96c23209604fcbdfbe91495d8e868286a`; current candidate SHA-256: `da9cee25f7abffb4a40d161dbd88b68803807397adf3b961aa4625067e1263af`.
- **Review note:** Extended the existing Direct Host endpoint witness with an independent SQLite read of the authoritative sync event ID, operation, sequence, and synced bit after the Client command is accepted. The automatic controller/peer transport remains outside this test.

### 8. `AUX-026.concurrency` — PARTIAL

- **Action:** `AUTHOR_OR_EXTEND_SCOPED_WITNESS`; execution `NOT_RUN`.
- **Candidate:** `test/runtime_audit_t01c_m03_w1_local_auto_backup_concurrency_test.dart`; selector: overlapping local automatic backups reject the second writer
- **Source revision:** `8ce9eec206710712ef905081914fae73e795a2f0`; current candidate SHA-256: `981a6eed712a69d73933b994b3fa587f66969c2546b4fae4fa29f97b29f8f6f0`.
- **Review note:** The existing witness covers overlapping `createBackupNow` calls, not the after-login `runDueBackup` wrapper. `local_auto_backup_service_io.dart:115-134` uses `DateTime.now()` and a hard 02:00 due boundary without a clock seam. With M03 prohibited from app edits and execution prohibited, wrapper success cannot be deterministic here; keep PARTIAL and move on.

### 9. `AUX-026.cross_module` — PARTIAL

- **Action:** `AUTHOR_OR_EXTEND_SCOPED_WITNESS`; execution `NOT_RUN`.
- **Candidate:** `test/runtime_audit_t01c_m03_w1_local_auto_backup_physical_test.dart`; selector: automatic backup writes an inspectable encrypted archive to disk
- **Source revision:** `8ce9eec206710712ef905081914fae73e795a2f0`; current candidate SHA-256: `02ef49e561295169360a75b05f40b9593e0328f4f5f7f0379e3a42fd23316198`.
- **Review note:** The existing witness independently reads the emitted encrypted archive, but calls `createBackupNow` directly. `app_split_01.dart:143-155` and `local_auto_backup_service_io.dart:115-134` have a fixed 15-second login delay and hard wall-clock gate, with no test seam. Keep PARTIAL for the automatic parent trigger; no application edit is authorized.

### 10. `AUX-027.cross_module` — PARTIAL

- **Action:** `AUTHOR_OR_EXTEND_SCOPED_WITNESS`; execution `NOT_RUN`.
- **Candidate:** `test/runtime_audit_t01c_m03_w1_google_drive_auto_artifacts_test.dart`; selector: automatic Google Drive backup sends daily and retention artifacts
- **Source revision:** `8ce9eec206710712ef905081914fae73e795a2f0`; current candidate SHA-256: `9087646653ac62ef12161e558618fe7b940a3fbe98133f3ed16d6af60380e3f8`.
- **Review note:** The existing witness checks mocked Drive folder/upload artifacts from `createBackupNow`, but bypasses the after-login due wrapper. `app_split_01.dart:156-166` and `google_drive_backup_service_split_02.dart:363-378` use a fixed 15-second delay and hard 02:15 wall-clock gate with no clock seam. Keep PARTIAL for the trigger boundary; no live provider access or app edit.

## Resume point after batch 1, slice 2

Batch 1 IDs 11–20 remain. Next key is `AUX-027.restart`. Continue without redoing prior inventory; keep the ledger unchanged and commit the next 5–10 IDs as a separate slice.

## Batch 1 — IDs 11–15


### 11. `AUX-027.restart` — PARTIAL

- **Action:** `AUTHOR_OR_EXTEND_SCOPED_WITNESS`; execution `NOT_RUN`.
- **Candidate:** `test/runtime_audit_t01c_m03_w1_google_drive_auto_restart_test.dart`; selector: automatic Google Drive success checkpoint survives store reopen
- **Source revision:** `8ce9eec206710712ef905081914fae73e795a2f0`; current candidate SHA-256: `04a6da5f34206b0fe9537a6a726300bd3be15621f42b604c17599274b9a01081`.
- **Review note:** The pinned test uses a file-backed SQLite fixture, performs the mocked Drive upload, closes/reopens the store, and compares settings and the saved success checkpoint. It still invokes `createBackupNow` directly; the R10 trigger requirement remains blocked by the no-clock-seam 02:15 gate recorded for AUX-027.cross_module.

### 12. `AUX-051.calculation` — PARTIAL

- **Action:** `AUTHOR_OR_EXTEND_SCOPED_WITNESS`; execution `NOT_RUN`.
- **Candidate:** `test/runtime_audit_t01c_m03_w1_assistant_pdf_calculation_test.dart`; selector: assistant PDF export uses the calculated sales summary
- **Source revision:** `8ce9eec206710712ef905081914fae73e795a2f0`; current candidate SHA-256: `77ea0f1f1584e02760b9d07f19817aca9f6406415b3336ca19877f7188e889f9`.
- **Review note:** The candidate runs the real sales-summary tool, asserts one invoice and gross USD 36, passes that report through the PDF button, and reads the emitted PDF header. The output text/content is not decoded, so the exact number in the PDF remains unproven and the key remains PARTIAL.

### 13. `AUX-058.concurrency` — PARTIAL

- **Action:** `AUTHOR_OR_EXTEND_SCOPED_WITNESS`; execution `NOT_RUN`.
- **Candidate:** `test/runtime_audit_t01c_m03_w3_shutdown_concurrency_test.dart`; selector: M03 overlapping graceful database shutdowns preserve committed data
- **Source revision:** `8ce9eec206710712ef905081914fae73e795a2f0`; current candidate SHA-256: `745f2fc6b95991a353f58edfe687036a861363b52284af7f27409ae41b424985`.
- **Review note:** The file-backed witness proves two overlapping shutdown-helper calls preserve a committed SQLite row after reopen. It does not invoke the Windows close-request callback or the application active-exit guard; those remain the precise missing parent boundary.

### 14. `AUX-069.concurrency` — PARTIAL

- **Action:** `AUTHOR_OR_EXTEND_SCOPED_WITNESS`; execution `NOT_RUN`.
- **Candidate:** `test/runtime_audit_t01c_m03_w1_direct_setup_claim_concurrency_test.dart`; selector: overlapping Direct Setup taps issue only one pending claim
- **Source revision:** `8ce9eec206710712ef905081914fae73e795a2f0`; current candidate SHA-256: `ba995549c48ea217284d54fb23b4951a8b051a68699f64049871fc3d7a629033`.
- **Review note:** The witness holds a pre-claim request and confirms a second tap cannot issue another claim. It injects failure before any successful claim, so post-claim rollback/interleaving is not covered; preserve PARTIAL.

### 15. `AUX-069.cross_module` — PARTIAL

- **Action:** `AUTHOR_OR_EXTEND_SCOPED_WITNESS`; execution `NOT_RUN`.
- **Candidate:** `test/runtime_audit_t01c_m03_w1_direct_setup_success_flow_test.dart`; selector: Sync Setup completes a successful Direct pairing and snapshot
- **Source revision:** `8ce9eec206710712ef905081914fae73e795a2f0`; current candidate SHA-256: `e9667ffc57098fb834c74fa60810c6ede59477c2ab518229f6940cfdb36ac524`.
- **Review note:** Extended the Direct setup witness to export a full snapshot from a separate Host fixture containing a named product, then pair a fresh Client fixture and assert the imported product in the Client store after the real setup flow. Both fixtures use the same declared store scope; execution remains NOT_RUN.

## Resume point after batch 1, slice 3

Batch 1 IDs 16–20 remain. Next key is `AUX-002.retry_idempotency`. Continue with the pinned source/witness evidence review, record any exact uncovered semantics, and proceed to batch 2 after sequence 20.

## Batch 1 — IDs 16–20


### 16. `AUX-002.retry_idempotency` — PARTIAL

- **Action:** `REVIEW_PINNED_WITNESS_THEN_EXTEND_IF_NEEDED`; execution `NOT_RUN`.
- **Candidate:** `test/runtime_audit_t01c_m03_w2_update_download_retry_idempotency_test.dart`; selector: M03 retrying the same Windows update reuses one local artifact path
- **Source revision:** `5f354fab00ae0865664ef7992747494ecfcec0ba`; current candidate SHA-256: `ebe9fb20bb74c6a05f951e7dab26bbc19505bcffcd0c56a4cfc734b26aaf25c4`.
- **Review note:** Rebased the candidate against the current attempt-owned installer implementation. It retries the exact same version/build twice, asserts two GETs and two distinct valid local installer artifacts, and checks the durable download record points to the second attempt. This documents repeat side effects rather than claiming idempotency; PARTIAL remains.

### 17. `AUX-013.retry_idempotency` — PARTIAL

- **Action:** `REVIEW_PINNED_WITNESS_THEN_EXTEND_IF_NEEDED`; execution `NOT_RUN`.
- **Candidate:** `test/runtime_audit_t01c_m03_w3_checkpoint_replay_identity_test.dart`; selector: M03 replaying a completed checkpoint request creates another artifact
- **Source revision:** `874d70dc90f496892a16a8bd68a1812c8f0bbdba`; current candidate SHA-256: `e97fa32d3f19676064ab89c63d4da5abb908fe5a9e104c4a2371f2a5cba376fd`.
- **Review note:** The pinned local checkpoint test repeats the same action and asserts two distinct `.vtb` files plus two audit rows. The service exposes no stable request ID; the exact duplicate-effect behavior is evidenced, but no approved replay policy or deduplication exists. Keep PARTIAL.

### 18. `AUX-021.failure_atomicity` — PARTIAL

- **Action:** `REVIEW_PINNED_WITNESS_THEN_EXTEND_IF_NEEDED`; execution `NOT_RUN`.
- **Candidate:** `test/runtime_audit_t01c_m03_w1_admin_subscriber_edit_failure_atomicity_test.dart`; selector: failed subscriber edit leaves the displayed profile unchanged
- **Source revision:** `8ce9eec206710712ef905081914fae73e795a2f0`; current candidate SHA-256: `db0e2be5bf81e6f4f692259b90f363c0b69c1f04111de405e7e105890d15b83a`.
- **Review note:** The widget test sends the actual PATCH path and injects a 503, then checks the UI still shows the preimage and allows cancel. The provider database is mocked, so durable external preimage across service/process restart is not proven; keep PARTIAL.

### 19. `AUX-021.retry_idempotency` — PARTIAL

- **Action:** `REVIEW_PINNED_WITNESS_THEN_EXTEND_IF_NEEDED`; execution `NOT_RUN`.
- **Candidate:** `test/runtime_audit_t01c_m03_w1_subscriber_replay_boundary_test.mjs`; selector: replaying the same subscriber update writes all three rows again
- **Source revision:** `8ce9eec206710712ef905081914fae73e795a2f0`; current candidate SHA-256: `c31343248641fca74125a591f6c19fbf5ebe7840086ceedbada2004525d37f64`.
- **Review note:** The Node handler witness sends the same subscriber update body twice through the actual handler with an isolated query recorder. It observes account/store/subscription UPDATE on both calls and updated_at side effects; no request identity/deduplication is present. This is concrete replay evidence, not success idempotency.

### 20. `AUX-022.retry_idempotency` — PARTIAL

- **Action:** `REVIEW_PINNED_WITNESS_THEN_EXTEND_IF_NEEDED`; execution `NOT_RUN`.
- **Candidate:** `test/runtime_audit_t01c_m03_w3_admin_subscriber_delete_boundary_test.dart`; selector: M03 replayed subscriber delete sends the same account twice
- **Source revision:** `874d70dc90f496892a16a8bd68a1812c8f0bbdba`; current candidate SHA-256: `465c921da454a28e7aca785fcdce1d4f735c8ba8120ec875c3c3ffc6ff183445`.
- **Review note:** The service test dispatches the same delete twice with the same account ID and observes two successful mock responses. The remote receiver’s cardinality and retry after uncertain commit are not available without live control-plane state; keep PARTIAL.

## Batch 1 complete; resume at batch 2

All 20 assigned batch 1 IDs have a pinned or extended candidate witness and an exact scope note; no status was promoted. Next R10 ID is `AUX-023.retry_idempotency` (batch 2, sequence 21). Continue there without rerunning prior rows.

## Batch 2 — IDs 21–25


### 21. `AUX-023.retry_idempotency` — PARTIAL

- **Action:** `REVIEW_PINNED_WITNESS_THEN_EXTEND_IF_NEEDED`; execution `NOT_RUN`.
- **Candidate:** `test/runtime_audit_t01c_m03_w2_admin_password_reset_auth_boundary_test.dart`; selector: M03 replayed subscriber password reset sends two requests without replay identity
- **Source revision:** `5f354fab00ae0865664ef7992747494ecfcec0ba`; current candidate SHA-256: `65d3129cea4879305872877e162451c6fb895cc348b332f9f2db59058a70552c`.
- **Review note:** Same password-reset request body is sent twice through the actual subscriber handler; the witness records two POST operations with no idempotency token and distinct reset codes. It demonstrates repeat effects; no replay contract exists, so PARTIAL.

### 22. `AUX-025.failure_atomicity` — PARTIAL

- **Action:** `REVIEW_PINNED_WITNESS_THEN_EXTEND_IF_NEEDED`; execution `NOT_RUN`.
- **Candidate:** `test/runtime_audit_t01c_m03_w1_auto_direct_sync_failure_atomicity_test.dart`; selector: automatic Direct sync keeps its local queue preimage when ICE setup fails
- **Source revision:** `8ce9eec206710712ef905081914fae73e795a2f0`; current candidate SHA-256: `f328816d13136700fe61f347bc7d624ab88d54ce0a448e8fbfcb0fd70d6f7c32`.
- **Review note:** The unrun test compares queue and product preimages around HTTP 500 at ICE setup. This failure is before any peer session/push/ACK begins, so it does not establish later sync failure atomicity; exact durable outbox and applied-peer boundaries remain open.

### 23. `AUX-026.failure_atomicity` — PARTIAL

- **Action:** `REVIEW_PINNED_WITNESS_THEN_EXTEND_IF_NEEDED`; execution `NOT_RUN`.
- **Candidate:** `test/runtime_audit_t01c_m03_w1_local_auto_backup_failure_test.dart`; selector: invalid backup root leaves no artifact or success checkpoint
- **Source revision:** `8ce9eec206710712ef905081914fae73e795a2f0`; current candidate SHA-256: `671e95450544f4a078f558773a34aa0327e9563cb8e5eb79acffa91e9ee3b440`.
- **Review note:** The candidate uses a file as the backup root and confirms no Daily artifacts or changed success checkpoint after directory setup fails. It covers pre-creation only; no post-staging archive write fault oracle is available in the service, so PARTIAL.

### 24. `AUX-027.failure_atomicity` — PARTIAL

- **Action:** `REVIEW_PINNED_WITNESS_THEN_EXTEND_IF_NEEDED`; execution `NOT_RUN`.
- **Candidate:** `test/runtime_audit_t01c_m03_w1_google_drive_upload_failure_atomicity_test.dart`; selector: rejected Google Drive upload preserves the previous success checkpoint
- **Source revision:** `8ce9eec206710712ef905081914fae73e795a2f0`; current candidate SHA-256: `f55c6fbedd99460cbe571763877d0d284099abc51a0e869868174c6db5970955`.
- **Review note:** The candidate drives the actual Google Drive worker through mocked folder setup and a 503 upload, then verifies the old last-success timestamp is unchanged and error status is set. It covers failure before remote artifact commit, not a post-upload metadata/storage fault.

### 25. `AUX-027.retry_idempotency` — PARTIAL

- **Action:** `REVIEW_PINNED_WITNESS_THEN_EXTEND_IF_NEEDED`; execution `NOT_RUN`.
- **Candidate:** `test/runtime_audit_t01c_m03_w1_google_drive_auto_retry_test.dart`; selector: automatic Google Drive upload retry leaves one artifact per cadence
- **Source revision:** `8ce9eec206710712ef905081914fae73e795a2f0`; current candidate SHA-256: `e13c87a80a582a861cacc283b6fbb9ea29e499f06896c2765df339fe6c555160`.
- **Review note:** The candidate retries the auto artifact worker after a rejected first upload and checks one successful artifact for each cadence plus no premature checkpoint. It calls createBackupNow directly, bypassing the wall-clock due wrapper; that trigger boundary remains PARTIAL.

## Resume point after batch 2, slice 1

Next key is `AUX-047.retry_idempotency` (sequence 26). Continue through sequence 30, then batch 3 at sequence 31.

## Batch 2 — IDs 26–30


### 26. `AUX-047.retry_idempotency` — PARTIAL

- **Action:** `REVIEW_PINNED_WITNESS_THEN_EXTEND_IF_NEEDED`; execution `NOT_RUN`.
- **Candidate:** `test/runtime_audit_t01c_m03_w3_assistant_rename_replay_test.dart`; selector: M03 replaying the same history rename updates its timestamp again
- **Source revision:** `874d70dc90f496892a16a8bd68a1812c8f0bbdba`; current candidate SHA-256: `f14016b79317e6fc51dd6659f9f9eccd0a4001bb5a0c077568be898868140d00`.
- **Review note:** The UI action repeats the same rename and the witness reads SQLite after each call: title remains equal while updated_at changes. The source exposes no stable replay identity. This is scoped duplicate-effect evidence, not idempotent success; preserve PARTIAL.

### 27. `AUX-051.cross_module` — PARTIAL

- **Action:** `REVIEW_PINNED_WITNESS_THEN_EXTEND_IF_NEEDED`; execution `NOT_RUN`.
- **Candidate:** `test/runtime_audit_w21_assistant_exports_behavior_test.dart`; selector: PDF report export writes a PDF file to the chosen temp path
- **Source revision:** `ca70c8a96c23209604fcbdfbe91495d8e868286a`; current candidate SHA-256: `270392a78bddec8c0d64cd9fa8aa6a321f3a4a7f95554ed4cc23cfac45b572f6`.
- **Review note:** The existing W21 PDF witness drives the chosen-path writer and confirms PDF framing/file creation. It does not decode the PDF report contents or compare the displayed calculated value with text inside the artifact; keep PARTIAL.

### 28. `AUX-058.failure_atomicity` — PARTIAL

- **Action:** `REVIEW_PINNED_WITNESS_THEN_EXTEND_IF_NEEDED`; execution `NOT_RUN`.
- **Candidate:** `test/runtime_audit_w18_shutdown_checkpoint_failure_behavior_test.dart`; selector: busy shutdown checkpoint closes safely and preserves committed WAL data
- **Source revision:** `ca70c8a96c23209604fcbdfbe91495d8e868286a`; current candidate SHA-256: `2311506ab4b86614787430aebe22352e6bc569b9a360abc4d0ba31e19f6846c9`.
- **Review note:** The existing shutdown checkpoint witness injects a busy WAL checkpoint and independently reopens the file to confirm committed data. It exercises the shutdown helper but not the Windows close-request path or app exit guard; keep PARTIAL.

### 29. `AUX-067.failure_atomicity` — PARTIAL

- **Action:** `REVIEW_PINNED_WITNESS_THEN_EXTEND_IF_NEEDED`; execution `NOT_RUN`.
- **Candidate:** `test/runtime_audit_t01c_m03_w2_direct_host_failure_atomicity_test.dart`; selector: M03 failed Host listener start retries without changing business state
- **Source revision:** `5f354fab00ae0865664ef7992747494ecfcec0ba`; current candidate SHA-256: `346ca061ca1bbf68aac9c88b07ad7eb02ed7ceda6fe271ad0db11a782f76d82e`.
- **Review note:** The Direct Host listener candidate injects ICE bootstrap 500, then a scheduled retry with 404 and verifies host identity, product state, and durable queue preimage. It does not force a failure after a remote business change has been applied; preserve the narrow boundary.

### 30. `AUX-069.failure_atomicity` — PARTIAL

- **Action:** `REVIEW_PINNED_WITNESS_THEN_EXTEND_IF_NEEDED`; execution `NOT_RUN`.
- **Candidate:** `test/runtime_audit_t01c_m03_w1_direct_pairing_provisional_rollback_test.dart`; selector: failed post-claim Direct snapshot restores provisional identity and settings
- **Source revision:** `8ce9eec206710712ef905081914fae73e795a2f0`; current candidate SHA-256: `6a023a344c99b5b26eead5944e0ba3dbff69f2fb0251e207c15a5758d7b66e36`.
- **Review note:** Static review of the exact R9 witness finds stronger evidence than its summary states: this file-backed test compares identity/settings before and after injected post-claim snapshot failure, closes/reopens the same SQLite file, and compares them again. R9’s “does not reopen” caveat is stale. The test still covers one snapshot sequence and does not certify all restore/service effects; retain PARTIAL and flag the stale description for central review.

## Resume point after batch 2, slice 2

Next R10 assignment is `AUX-075.concurrency` (batch 3, sequence 31).

## Batch 3 — IDs 31–40


### 31. `AUX-075.concurrency` — PARTIAL

- **Action:** `REVIEW_PINNED_WITNESS_THEN_EXTEND_IF_NEEDED`; execution `NOT_RUN`.
- **Candidate:** `test/runtime_audit_t01c_m03_w3_direct_repair_retry_identity_test.dart`; selector: M03 overlapping Direct legacy-link repairs preserve both requests
- **Source revision:** `874d70dc90f496892a16a8bd68a1812c8f0bbdba`; current candidate SHA-256: `55608b9d1b872cbb9dd651fd4b3628116a3a982b4d02455fab94b57f384fc7d1`.
- **Review note:** Two Host repair calls are held until both POSTs arrive; the candidate asserts distinct client IDs and the same Host ID in both bodies. It does not observe receiver concurrency or server durable registry results; keep PARTIAL.

### 32. `AUX-075.failure_atomicity` — PARTIAL

- **Action:** `REVIEW_PINNED_WITNESS_THEN_EXTEND_IF_NEEDED`; execution `NOT_RUN`.
- **Candidate:** `test/runtime_audit_t01c_m03_w3_direct_repair_retry_identity_test.dart`; selector: M03 failed Direct legacy-link repair leaves local SQLite unchanged
- **Source revision:** `874d70dc90f496892a16a8bd68a1812c8f0bbdba`; current candidate SHA-256: `55608b9d1b872cbb9dd651fd4b3628116a3a982b4d02455fab94b57f384fc7d1`.
- **Review note:** An injected 503 is followed by an ordered independent `local_key_values` read proving the full local SQLite preimage is unchanged. Remote partial-repair effects cannot be observed without the control-plane server; keep PARTIAL.

### 33. `AUX-075.retry_idempotency` — PARTIAL

- **Action:** `REVIEW_PINNED_WITNESS_THEN_EXTEND_IF_NEEDED`; execution `NOT_RUN`.
- **Candidate:** `test/runtime_audit_t01c_m03_w3_direct_repair_retry_identity_test.dart`; selector: M03 replayed Direct legacy-link repair sends the same client IDs
- **Source revision:** `874d70dc90f496892a16a8bd68a1812c8f0bbdba`; current candidate SHA-256: `55608b9d1b872cbb9dd651fd4b3628116a3a982b4d02455fab94b57f384fc7d1`.
- **Review note:** The same linked-client repair intent is sent twice with identical bodies. The witness proves duplicate dispatch only; receiver dedupe/cardinality and the owning Settings page route remain unobserved.

### 34. `AUX-076.failure_atomicity` — PARTIAL

- **Action:** `REVIEW_PINNED_WITNESS_THEN_EXTEND_IF_NEEDED`; execution `NOT_RUN`.
- **Candidate:** `test/runtime_audit_t01c_m03_w1_direct_monitoring_failure_atomicity_test.dart`; selector: failed local Direct registry adoption leaves no partial row
- **Source revision:** `8ce9eec206710712ef905081914fae73e795a2f0`; current candidate SHA-256: `e06d71436c8879b9612ae4f39c47fa440b33a88f8cfa1955e0c37cf072581404`.
- **Review note:** The test injects an SQLite abort during local registry adoption and verifies a fresh local read sees no partially persisted registry row. It does not verify remote source state or successful retry/adoption.

### 35. `AUX-078.concurrency` — PARTIAL

- **Action:** `REVIEW_PINNED_WITNESS_THEN_EXTEND_IF_NEEDED`; execution `NOT_RUN`.
- **Candidate:** `test/runtime_audit_t01c_m03_w3_direct_entitlement_cache_test.dart`; selector: M03 overlapping Direct entitlement refreshes persist one coherent cache
- **Source revision:** `874d70dc90f496892a16a8bd68a1812c8f0bbdba`; current candidate SHA-256: `566552453217e185fba4a45eb94393638cd4de4c7bb7b9bcfae86992ef9fcffd`.
- **Review note:** Two refresh calls share the same controlled account response; the candidate independently reads one persisted account-auth cache row with refreshed token and Direct entitlement. The Settings UI overlap and provider rotation are not covered.

### 36. `AUX-078.failure_atomicity` — PARTIAL

- **Action:** `REVIEW_PINNED_WITNESS_THEN_EXTEND_IF_NEEDED`; execution `NOT_RUN`.
- **Candidate:** `test/runtime_audit_t01c_m03_w3_direct_entitlement_cache_test.dart`; selector: M03 failed Direct entitlement refresh preserves cached session state
- **Source revision:** `874d70dc90f496892a16a8bd68a1812c8f0bbdba`; current candidate SHA-256: `566552453217e185fba4a45eb94393638cd4de4c7bb7b9bcfae86992ef9fcffd`.
- **Review note:** A mocked 503 preserves the exact account cache JSON and loaded account token/entitlement. This is local failure safety; no remote mutation/postimage or Settings fallback is observed.

### 37. `AUX-078.retry_idempotency` — PARTIAL

- **Action:** `REVIEW_PINNED_WITNESS_THEN_EXTEND_IF_NEEDED`; execution `NOT_RUN`.
- **Candidate:** `test/runtime_audit_t01c_m03_w3_direct_entitlement_cache_test.dart`; selector: M03 successful Direct entitlement refresh persists account cache result
- **Source revision:** `874d70dc90f496892a16a8bd68a1812c8f0bbdba`; current candidate SHA-256: `566552453217e185fba4a45eb94393638cd4de4c7bb7b9bcfae86992ef9fcffd`.
- **Review note:** The stable refresh token is sent twice and both success results are cached. The server-side rotation/deduplication and owning Settings retry route remain unknown.

### 38. `SYS-002.retry_idempotency` — PARTIAL

- **Action:** `REVIEW_PINNED_WITNESS_THEN_EXTEND_IF_NEEDED`; execution `NOT_RUN`.
- **Candidate:** `test/runtime_audit_t01c_m03_w1_selected_backup_import_retry_test.dart`; selector: replaying the same selected-products restore keeps one durable row
- **Source revision:** `8ce9eec206710712ef905081914fae73e795a2f0`; current candidate SHA-256: `c5bb6b31d2e52d28317784190bd5a2465d610bb42905a914b1884dab602d117e`.
- **Review note:** Two separately authorized imports of the selected-products backup leave one product row in memory and `products_v4`. The witness does not cover batches, allocations, warehouse inventory, or stock operations.

### 39. `SYS-005.retry_idempotency` — PARTIAL

- **Action:** `REVIEW_PINNED_WITNESS_THEN_EXTEND_IF_NEEDED`; execution `NOT_RUN`.
- **Candidate:** `test/runtime_audit_t01c_m03_w1_direct_recovery_retry_test.dart`; selector: replaying a denied Direct recovery claim has no local side effects
- **Source revision:** `8ce9eec206710712ef905081914fae73e795a2f0`; current candidate SHA-256: `16e7b9518e8a9fa8d816dd2d278f61a63a2b357e23baa998898b2ac5c6247f7a`.
- **Review note:** The same expired Direct recovery claim body is posted twice; two 409 results leave local identity unchanged. Successful recovery replay, relay effects, and post-claim state are untested.

### 40. `SYS-006.failure_atomicity` — PARTIAL

- **Action:** `REVIEW_PINNED_WITNESS_THEN_EXTEND_IF_NEEDED`; execution `NOT_RUN`.
- **Candidate:** `test/runtime_audit_t01c_m03_w2_rebuild_snapshot_failure_test.dart`; selector: SYS-006 failed Host snapshot chunk leaves the Client preimage intact
- **Source revision:** `5f354fab00ae0865664ef7992747494ecfcec0ba`; current candidate SHA-256: `6fa80dc158f9e4321414d3ee58ff3b0099cbb47606678a64080668e45f5f5cdd`.
- **Review note:** Extended the failed Host snapshot-chunk witness with an independent SQLite `products_v4` read; Client product ID/name/stock now remain at their persisted preimage as well as the runtime preimage. It still injects failure before the multi-table restore commit, so keep PARTIAL.

## Resume point after batch 3, slice 1

Next R10 assignment is `SYS-007.retry_idempotency` (sequence 41). Continue in assignment order.

## Batch 4 — IDs 41–50


### 41. `SYS-013.invalid_boundary` — PARTIAL

- **Action:** `REVIEW_PINNED_WITNESS_THEN_EXTEND_IF_NEEDED`; execution `NOT_RUN`.
- **Candidate:** `test/runtime_audit_t01c_m03_w1_lan_pairing_empty_code_boundary_test.dart`; selector: blank LAN pairing code is sent empty and rejected without local pairing
- **Source revision:** `8ce9eec206710712ef905081914fae73e795a2f0`; current candidate SHA-256: `7555714621c775ee4e2b412e769f653a694d38c6848b8b419ff347e7be235575`.
- **Review note:** Blank LAN code is trimmed to empty, sent once, and rejected with 401 while local identity bytes and LAN settings remain unchanged. Server-side code-state validation is not observed.

### 42. `SYS-015.failure_atomicity` — PARTIAL

- **Action:** `REVIEW_PINNED_WITNESS_THEN_EXTEND_IF_NEEDED`; execution `NOT_RUN`.
- **Candidate:** `test/runtime_audit_t01c_m03_w2_sync_invalid_boundary_test.dart`; selector: SYS-015 failed Sync now preserves durable pending preimage
- **Source revision:** `5f354fab00ae0865664ef7992747494ecfcec0ba`; current candidate SHA-256: `5f92bf1a82c4b08722f45a413c129997eb91064b197286dd02db1dc2129eddbf`.
- **Review note:** Settings Sync now receives one mocked pull 503; cursor, visible pending state, durable product state, event IDs, and queue IDs remain at the preimage. Remote peer state and retry after failure are unobserved.

### 43. `SYS-019.failure_atomicity` — PARTIAL

- **Action:** `REVIEW_PINNED_WITNESS_THEN_EXTEND_IF_NEEDED`; execution `NOT_RUN`.
- **Candidate:** `test/runtime_audit_w20_host_device_behavior_test.dart`; selector: Direct approval failure and retry do not mutate local transfer state
- **Source revision:** `680c13c8a9713e897a560de961a3326bf0839504`; current candidate SHA-256: `a1674523fc9319c941552f2efc1eae851b557d73961eac9264602f17ec38467f`.
- **Review note:** Pinned at its exact immutable revision; the approval failure/retry witness compares local transfer state around a controlled provider response. External durable server transition is not observed.

### 44. `SYS-023.sync` — PARTIAL

- **Action:** `REVIEW_PINNED_WITNESS_THEN_EXTEND_IF_NEEDED`; execution `NOT_RUN`.
- **Candidate:** `test/runtime_audit_t01c_m03_w3_clear_sync_boundary_retry_test.dart`; selector: M03 Settings clear action updates persisted sync changes and queue
- **Source revision:** `874d70dc90f496892a16a8bd68a1812c8f0bbdba`; current candidate SHA-256: `bdb69feec30efb7523ae18699e4f99d60a1924237a38b0c93b0e355a5e142593`.
- **Review note:** Settings Clear removes invalid pending identity state and queue rows, persists empty data, preserves identity bytes, and creates no identity sync event. No outgoing transport or peer ACK is exercised.

### 45. `SYS-024.invalid_boundary` — PARTIAL

- **Action:** `REVIEW_PINNED_WITNESS_THEN_EXTEND_IF_NEEDED`; execution `NOT_RUN`.
- **Candidate:** `test/runtime_audit_t01c_m03_w2_suspend_blank_device_boundary_test.dart`; selector: SYS-024 blank device id reaches Direct suspend boundary
- **Source revision:** `5f354fab00ae0865664ef7992747494ecfcec0ba`; current candidate SHA-256: `94f01d3ef131d5b5bbdfb86eafb21288a7baa6878b14aa9528e647951c61279e`.
- **Review note:** Whitespace-only device ID is forwarded to one mocked Direct POST and rejected with 400 without local suspended-device state. Server-side validation remains unobserved.

### 46. `SYS-025.concurrency` — PARTIAL

- **Action:** `REVIEW_PINNED_WITNESS_THEN_EXTEND_IF_NEEDED`; execution `NOT_RUN`.
- **Candidate:** `test/runtime_audit_w20_host_device_behavior_test.dart`; selector: concurrent duplicate wipe acknowledgments do not finalize either device deletion
- **Source revision:** `680c13c8a9713e897a560de961a3326bf0839504`; current candidate SHA-256: `a1674523fc9319c941552f2efc1eae851b557d73961eac9264602f17ec38467f`.
- **Review note:** Pinned witness holds concurrent duplicate wipe acknowledgments and checks neither deletion is finalized. It does not concurrently apply revoke/permanent-delete transitions or verify client wipe completion.

### 47. `SYS-025.failure_atomicity` — PARTIAL

- **Action:** `REVIEW_PINNED_WITNESS_THEN_EXTEND_IF_NEEDED`; execution `NOT_RUN`.
- **Candidate:** `test/runtime_audit_t01c_m03_w2_device_delete_remote_failure_test.dart`; selector: SYS-025 failed remote revoke leaves durable wipe pending state
- **Source revision:** `5f354fab00ae0865664ef7992747494ecfcec0ba`; current candidate SHA-256: `138a8aa4c8a157cc2c202ab9f9fedd457e382aa6182997455b9207b17ad03bda`.
- **Review note:** The real Settings delete/revoke path receives 503 and preserves paired-device/registry state plus durable wipe-pending records for retry. Successful revoke and client wipe completion remain outside the witness.

### 48. `SYS-026.failure_atomicity` — PARTIAL

- **Action:** `REVIEW_PINNED_WITNESS_THEN_EXTEND_IF_NEEDED`; execution `NOT_RUN`.
- **Candidate:** `test/runtime_audit_w20_host_device_behavior_test.dart`; selector: LAN wipe acknowledgments require the addressed device token and retain pending records
- **Source revision:** `680c13c8a9713e897a560de961a3326bf0839504`; current candidate SHA-256: `a1674523fc9319c941552f2efc1eae851b557d73961eac9264602f17ec38467f`.
- **Review note:** Pinned witness verifies LAN wipe-ack token targeting and retained pending records. It does not inject a late failure after command state changes or prove client wipe completion.

### 49. `SYS-036.retry_idempotency` — PARTIAL

- **Action:** `REVIEW_PINNED_WITNESS_THEN_EXTEND_IF_NEEDED`; execution `NOT_RUN`.
- **Candidate:** `test/runtime_audit_w18_database_sql_behavior_test.dart`; selector: write scripts roll back partial failure and successful retries survive reopen
- **Source revision:** `dc015c3112b3f4bc8c9a7420fe483de9cec566f9`; current candidate SHA-256: `5457c797c33f103a252be977fdbf94219d13d8a8f0678486b9a89c6e1a018485`.
- **Review note:** Pinned file-backed SQL editor evidence shows write scripts roll back a partial failure and successful retries survive reopen. It does not replay a stable SQL intent with an exact duplicate-side-effect oracle.

### 50. `AUX-002.cross_module` — MISSING

- **Action:** `TRACE_EXACT_ROUTE_THEN_AUTHOR_WITNESS_OR_REFER_SPECIFIC_DEFECT`; execution `NOT_RUN`.
- **Candidate:** `test/runtime_audit_t01c_m03_update_download_ui_handoff_test.dart`; selector: M03 Settings download hands the validated installer path to update UI
- **Source revision:** `ca70c8a96c23209604fcbdfbe91495d8e868286a`; current candidate SHA-256: `32dcf5bc611b94805e4175a8c6460637b5c6266a78415fb67ec7e0dd2ee71ac6`.
- **Review note:** New Windows-gated widget/service witness drives Settings manifest check and download via loopback, reads validated installer bytes and durable path, and checks the UI transitions to `update_now`. It stops before installer launch; execution `NOT_RUN`.

## Resume point after batch 3, slice 2

Batch 3 IDs 41–50 are recorded; next R10 assignment is `AUX-003.cross_module` (sequence 51).

## Batch 4 — IDs 51–60


### 51. `AUX-004.reversal` — MISSING

- **Action:** `TRACE_EXACT_ROUTE_THEN_AUTHOR_WITNESS_OR_REFER_SPECIFIC_DEFECT`; execution `NOT_RUN`.
- **Candidate/source:** `lib/core/sync_unified/unified_snapshot_lifecycle.dart`; selector/route: UnifiedSnapshotLifecycle.applyEnvelope → cleanupSoftDeletedRecords
- **Source revision:** `ca70c8a96c23209604fcbdfbe91495d8e868286a`; current source/witness SHA-256: `4028a9c3a1e757b3c73830e355a7ee59eb13644f35f6c45e355f434f67b5c622`.
- **Review note:** Static trace: applyEnvelope imports the snapshot, then conditionally invokes cleanupSoftDeletedRecords (`unified_snapshot_lifecycle.dart:35-43`). Cleanup removes expired records from in-memory collections and rebuilds indexes before `_saveSyncStateOnly()` (`app_store_persistence_sync_core_maintenance.dart:139-259`). A persistence failure may leave the app-visible preimage changed while durable state remains old; no rollback is visible in this route. **Referral to central architect as a potential atomicity/reversal defect**, unconfirmed because tests cannot run here. No code changed.

### 52. `AUX-011.concurrency` — MISSING

- **Action:** `TRACE_EXACT_ROUTE_THEN_AUTHOR_WITNESS_OR_REFER_SPECIFIC_DEFECT`; execution `NOT_RUN`.
- **Candidate/source:** `test/runtime_audit_t01c_m03_w1_auto_direct_sync_concurrency_test.dart`; selector/route: overlapping automatic Direct starts share one in-flight client bootstrap
- **Source revision:** `8ce9eec206710712ef905081914fae73e795a2f0`; current source/witness SHA-256: `2a4f175a65bd43bd8573bdc398d7be37c49ce4b8a230834b08032bfd2adc2247`.
- **Review note:** Startup schedules LAN and Direct auto controllers after login (`app_split_01.dart:128-137`). The pinned direct-controller overlap witness covers an ICE bootstrap only, not the startup-to-controller route or concurrent LAN and Direct transitions. The fixed startup delay and timer route have no injection seam; keep open.

### 53. `AUX-011.permissions` — MISSING

- **Action:** `TRACE_EXACT_ROUTE_THEN_AUTHOR_WITNESS_OR_REFER_SPECIFIC_DEFECT`; execution `NOT_RUN`.
- **Candidate/source:** `lib/app_split_01.dart`; selector/route: _startSyncAfterLogin requires activeUser and starts auto controllers
- **Source revision:** `ca70c8a96c23209604fcbdfbe91495d8e868286a`; current source/witness SHA-256: `8aa77b5851a2752a766fe45d9a374ef0c13da8e0a4a4db954c7ae54b5302dea9`.
- **Review note:** The indexed parent route requires an active logged-in user, then starts background controllers; source does not show a separate permission gate (`app_split_01.dart:128-137`). No owner-approved permission contract says which account roles may run these background requests. Do not infer permission acceptance or add an invented denial; central policy decision remains required.

### 54. `AUX-012.normal` — MISSING

- **Action:** `TRACE_EXACT_ROUTE_THEN_AUTHOR_WITNESS_OR_REFER_SPECIFIC_DEFECT`; execution `NOT_RUN`.
- **Candidate/source:** `lib/app_split_01.dart`; selector/route: _startBackupsAfterLogin → LocalAutoBackupService.runDueBackup / GoogleDriveBackupService.runDueBackup
- **Source revision:** `ca70c8a96c23209604fcbdfbe91495d8e868286a`; current source/witness SHA-256: `8aa77b5851a2752a766fe45d9a374ef0c13da8e0a4a4db954c7ae54b5302dea9`.
- **Review note:** The owning trigger waits 15 seconds after login before calling local and Drive runDueBackup (`app_split_01.dart:143-166`). Each service gates on `DateTime.now()` at 02:00/02:15 and daily checkpoint state, with no clock injection (`local_auto_backup_service_io.dart:115-134`, `google_drive_backup_service_split_02.dart:363-378`). Existing worker tests call createBackupNow directly; exact due-trigger success cannot be deterministic without a source seam, which M03 cannot add.

### 55. `AUX-012.sync` — MISSING

- **Action:** `TRACE_EXACT_ROUTE_THEN_AUTHOR_WITNESS_OR_REFER_SPECIFIC_DEFECT`; execution `NOT_RUN`.
- **Candidate/source:** `lib/app_split_01.dart`; selector/route: after-login automatic backup routes
- **Source revision:** `ca70c8a96c23209604fcbdfbe91495d8e868286a`; current source/witness SHA-256: `8aa77b5851a2752a766fe45d9a374ef0c13da8e0a4a4db954c7ae54b5302dea9`.
- **Review note:** The same after-login trigger invokes the local and Drive services independently after the wall-clock gate. Existing tests validate local archive/remote upload artifacts but do not assert a sync event, receiving peer state, or ACK from automatic backup. The service path has no sync receiver contract in the indexed trigger; central clarification of the exact sync obligation is needed.

### 56. `AUX-032.normal` — MISSING

- **Action:** `TRACE_EXACT_ROUTE_THEN_AUTHOR_WITNESS_OR_REFER_SPECIFIC_DEFECT`; execution `NOT_RUN`.
- **Candidate/source:** `test/runtime_audit_t01c_m03_update_download_ui_handoff_test.dart`; selector/route: M03 Settings download hands the validated installer path to update UI
- **Source revision:** `ca70c8a96c23209604fcbdfbe91495d8e868286a`; current source/witness SHA-256: `c5385b9c1c90b2648a3b6d343dcd9b2cdf94e2ffdcf19ed0a7cc24b2ad138680`.
- **Review note:** The new Windows-gated UI/service witness checks Settings release discovery, exact installer bytes, recorded path, and ready-to-install UI. It provides the owning success path and remains NOT_RUN.

### 57. `AUX-032.permissions` — MISSING

- **Action:** `TRACE_EXACT_ROUTE_THEN_AUTHOR_WITNESS_OR_REFER_SPECIFIC_DEFECT`; execution `NOT_RUN`.
- **Candidate/source:** `test/runtime_audit_t01c_m03_update_download_ui_handoff_test.dart`; selector/route: Settings Windows update access policy is unresolved
- **Source revision:** `ca70c8a96c23209604fcbdfbe91495d8e868286a`; current source/witness SHA-256: `c5385b9c1c90b2648a3b6d343dcd9b2cdf94e2ffdcf19ed0a7cc24b2ad138680`.
- **Review note:** Source exposes the Windows update action in Settings but has no role/permission guard around the update button. The requirement needs an owner-approved actor policy before a denial oracle can be specified; no access policy was inferred and no app source was changed.

### 58. `AUX-032.physical_reads_writes` — MISSING

- **Action:** `TRACE_EXACT_ROUTE_THEN_AUTHOR_WITNESS_OR_REFER_SPECIFIC_DEFECT`; execution `NOT_RUN`.
- **Candidate/source:** `test/runtime_audit_t01c_m03_update_download_ui_handoff_test.dart`; selector/route: M03 Settings download hands the validated installer path to update UI
- **Source revision:** `ca70c8a96c23209604fcbdfbe91495d8e868286a`; current source/witness SHA-256: `c5385b9c1c90b2648a3b6d343dcd9b2cdf94e2ffdcf19ed0a7cc24b2ad138680`.
- **Review note:** The new Windows-gated witness independently reads the staged installer bytes and queries the persisted download record/path after the Settings-triggered service call. It remains NOT_RUN.

### 59. `AUX-032.restart` — MISSING

- **Action:** `TRACE_EXACT_ROUTE_THEN_AUTHOR_WITNESS_OR_REFER_SPECIFIC_DEFECT`; execution `NOT_RUN`.
- **Candidate/source:** `test/runtime_audit_t01c_m03_update_download_ui_handoff_test.dart`; selector/route: M03 Settings download hands the validated installer path to update UI
- **Source revision:** `ca70c8a96c23209604fcbdfbe91495d8e868286a`; current source/witness SHA-256: `c5385b9c1c90b2648a3b6d343dcd9b2cdf94e2ffdcf19ed0a7cc24b2ad138680`.
- **Review note:** The new test uses a file-backed SQLite fixture, disposes and reopens the store after download, then checks a fresh AppUpdateService resolves the same record and the exact installer bytes remain readable. It remains NOT_RUN.

### 60. `AUX-034.cross_module` — MISSING

- **Action:** `TRACE_EXACT_ROUTE_THEN_AUTHOR_WITNESS_OR_REFER_SPECIFIC_DEFECT`; execution `NOT_RUN`.
- **Candidate/source:** `test/runtime_audit_t01c_m03_update_download_ui_handoff_test.dart`; selector/route: M03 Settings download hands the validated installer path to update UI
- **Source revision:** `ca70c8a96c23209604fcbdfbe91495d8e868286a`; current source/witness SHA-256: `c5385b9c1c90b2648a3b6d343dcd9b2cdf94e2ffdcf19ed0a7cc24b2ad138680`.
- **Review note:** The new UI/service test taps Update now but replaces `launchInstaller` with a recorder that throws before any OS installer launch or app exit. It asserts the validated path reaches the service consumer; actual installer launch/restart is deliberately outside the no-app/no-install protocol. This is scoped handoff evidence, not installation success.

## Resume point after batch 4

Next R10 assignment is `AUX-041.cross_module` (sequence 61). Continue in assignment order.

## Batch 5 — IDs 61–70


### 61. `AUX-034.reversal` — MISSING

- **Action:** `TRACE_EXACT_ROUTE_THEN_AUTHOR_WITNESS_OR_REFER_SPECIFIC_DEFECT`; execution `NOT_RUN`.
- **Candidate/source:** `test/runtime_audit_t01c_m03_update_download_ui_handoff_test.dart`; selector/route: M03 Settings download hands the validated installer path to update UI; fake launcher stops before OS launch
- **Source revision:** `ca70c8a96c23209604fcbdfbe91495d8e868286a`; current source/witness SHA-256: `c5385b9c1c90b2648a3b6d343dcd9b2cdf94e2ffdcf19ed0a7cc24b2ad138680`.
- **Review note:** The recorded Windows launch boundary invokes `launchInstaller`, then the shell exits after 500 ms. Proving rollback/compensation requires launching and observing an installed app version; R10 forbids app execution and the original task forbids installer/service effects. This is a precise environment boundary, not an acceptance claim.

### 62. `AUX-035.invalid_boundary` — MISSING

- **Action:** `TRACE_EXACT_ROUTE_THEN_AUTHOR_WITNESS_OR_REFER_SPECIFIC_DEFECT`; execution `NOT_RUN`.
- **Candidate/source:** `lib/core/services/windows_release_catalog_web.dart`; selector/route: WindowsReleaseItem.fromJson blank name/URL boundary
- **Source revision:** `ca70c8a96c23209604fcbdfbe91495d8e868286a`; current source/witness SHA-256: `91d2a85e3f516b6593b86f66c50a53e242381b34dc198bb3c90fcb9cc5c50009`.
- **Review note:** The release catalogue parser rejects blank names and defaults blank URLs to a local release path (`windows_release_catalog_web.dart:27-45`), but the selecting UI triggers a browser anchor download (`login_gate_page_methods_02.dart:320-333`). No browser/app execution is allowed here, so the invalid selection’s user-facing side effects remain unobserved.

### 63. `AUX-035.normal` — MISSING

- **Action:** `TRACE_EXACT_ROUTE_THEN_AUTHOR_WITNESS_OR_REFER_SPECIFIC_DEFECT`; execution `NOT_RUN`.
- **Candidate/source:** `lib/core/services/windows_release_catalog_web.dart`; selector/route: fetchReleases → selected WindowsReleaseItem → browser download anchor
- **Source revision:** `ca70c8a96c23209604fcbdfbe91495d8e868286a`; current source/witness SHA-256: `91d2a85e3f516b6593b86f66c50a53e242381b34dc198bb3c90fcb9cc5c50009`.
- **Review note:** Source path is catalogue fetch → sorted release list → selected item → `AnchorElement.click` (`windows_release_catalog_web.dart:56-120`, `login_gate_page_methods_02.dart:293-333`). The browser download cannot be exercised under R10’s no-app execution rule. Existing source test `runtime_audit_update_tools_test.dart` is structural only.

### 64. `AUX-035.permissions` — MISSING

- **Action:** `TRACE_EXACT_ROUTE_THEN_AUTHOR_WITNESS_OR_REFER_SPECIFIC_DEFECT`; execution `NOT_RUN`.
- **Candidate/source:** `lib/features/security/login_gate_page_methods_02.dart`; selector/route: _showWindowsInstallerReleases selected item download action
- **Source revision:** `ca70c8a96c23209604fcbdfbe91495d8e868286a`; current source/witness SHA-256: `b009977d0ec65479c4e45dcb66b953648378db567f2db0e5f03883c9c2e76b01`.
- **Review note:** No role/permission check appears in the selected release action; an approved permission contract for shell/browser downloads is absent. Do not invent an actor denial or click an external/browser download; keep MISSING for central policy review.

### 65. `AUX-035.physical_reads_writes` — MISSING

- **Action:** `TRACE_EXACT_ROUTE_THEN_AUTHOR_WITNESS_OR_REFER_SPECIFIC_DEFECT`; execution `NOT_RUN`.
- **Candidate/source:** `lib/core/services/windows_release_catalog_web.dart`; selector/route: WindowsReleaseCatalogService.download browser-managed file output
- **Source revision:** `ca70c8a96c23209604fcbdfbe91495d8e868286a`; current source/witness SHA-256: `91d2a85e3f516b6593b86f66c50a53e242381b34dc198bb3c90fcb9cc5c50009`.
- **Review note:** The owning web path hands a URL to a browser download anchor, so output lands in browser-managed storage rather than the app filesystem. Physical output cannot be independently read without browser interaction, prohibited by R10; keep open.

### 66. `AUX-035.restart` — MISSING

- **Action:** `TRACE_EXACT_ROUTE_THEN_AUTHOR_WITNESS_OR_REFER_SPECIFIC_DEFECT`; execution `NOT_RUN`.
- **Candidate/source:** `lib/core/services/windows_release_catalog_web.dart`; selector/route: selected Windows release browser download persistence boundary
- **Source revision:** `ca70c8a96c23209604fcbdfbe91495d8e868286a`; current source/witness SHA-256: `91d2a85e3f516b6593b86f66c50a53e242381b34dc198bb3c90fcb9cc5c50009`.
- **Review note:** The selected release uses browser-managed download state and writes no app-owned durable update record in this path. Browser process/file state cannot be tested here; applicability and required persistence policy need central owner review.

### 67. `AUX-056.concurrency` — MISSING

- **Action:** `TRACE_EXACT_ROUTE_THEN_AUTHOR_WITNESS_OR_REFER_SPECIFIC_DEFECT`; execution `NOT_RUN`.
- **Candidate/source:** `test/runtime_audit_update_tools_test.dart`; selector/route: startup update check guard and release build gate
- **Source revision:** `ca70c8a96c23209604fcbdfbe91495d8e868286a`; current source/witness SHA-256: `c1d85acb986236c38b2057a9c26da904be99266439ac7eaa22bb8bd482657d99`.
- **Review note:** `MainShell._checkForUpdates` has `_checkingForUpdate` overlap guard and no explicit release-mode test seam (`app_split_02.dart:127-169`). In test mode `kReleaseMode` is false and the method returns before the request. Exercising release startup would require app/release execution, prohibited by R10.

### 68. `AUX-056.cross_module` — MISSING

- **Action:** `TRACE_EXACT_ROUTE_THEN_AUTHOR_WITNESS_OR_REFER_SPECIFIC_DEFECT`; execution `NOT_RUN`.
- **Candidate/source:** `lib/app_split_02.dart`; selector/route: MainShell.initState → _checkForUpdates → AppUpdateService
- **Source revision:** `ca70c8a96c23209604fcbdfbe91495d8e868286a`; current source/witness SHA-256: `38ec679771fe2648983ddcb7e75081891f64ff98d943b1f9b88af6bc2c205747`.
- **Review note:** Source traces shell init → status listener → `_checkForUpdates` → `AppUpdateService.checkForUpdate` → restored installer path (`app_split_02.dart:90-169`). The existing worker witness covers manual Settings service handoff, not the release-only shell route; release-mode execution is blocked by `kReleaseMode` and R10.

### 69. `AUX-056.invalid_boundary` — MISSING

- **Action:** `TRACE_EXACT_ROUTE_THEN_AUTHOR_WITNESS_OR_REFER_SPECIFIC_DEFECT`; execution `NOT_RUN`.
- **Candidate/source:** `lib/app_split_02.dart`; selector/route: MainShell._checkForUpdates release-only gate
- **Source revision:** `ca70c8a96c23209604fcbdfbe91495d8e868286a`; current source/witness SHA-256: `38ec679771fe2648983ddcb7e75081891f64ff98d943b1f9b88af6bc2c205747`.
- **Review note:** Malformed/threshold release data is handled by AppUpdateService, but the shell caller short-circuits under debug/test `kReleaseMode == false`. No release app or Actions run is allowed, so the indexed startup error/invalid boundary cannot be behaviorally asserted; keep MISSING.

### 70. `AUX-056.normal` — MISSING

- **Action:** `TRACE_EXACT_ROUTE_THEN_AUTHOR_WITNESS_OR_REFER_SPECIFIC_DEFECT`; execution `NOT_RUN`.
- **Candidate/source:** `lib/app_split_02.dart`; selector/route: MainShell startup update check and restored installer path
- **Source revision:** `ca70c8a96c23209604fcbdfbe91495d8e868286a`; current source/witness SHA-256: `38ec679771fe2648983ddcb7e75081891f64ff98d943b1f9b88af6bc2c205747`.
- **Review note:** The source route registers update-state listener then starts a release-only check and restores a matching installer path. The call short-circuits in the permitted test environment because `kReleaseMode` is false; no runtime success is claimed.

## Resume point after batch 5

Next R10 assignment is `AUX-059.failure_atomicity` (sequence 71).

## Batch 4 — IDs 71–80

### 71. `AUX-056.physical_reads_writes` — MISSING

- **Action:** `TRACE_EXACT_ROUTE_THEN_AUTHOR_WITNESS_OR_REFER_SPECIFIC_DEFECT`; execution `NOT_RUN`.
- **Candidate/source:** `lib/app_split_02.dart`; selector/route: `MainShell.initState` → `_checkForUpdates` → `AppUpdateService.checkForUpdate` / `getDownloadedInstallerPath`
- **Source revision:** `ca70c8a96c23209604fcbdfbe91495d8e868286a`; current source SHA-256: `38ec679771fe2648983ddcb7e75081891f64ff98d943b1f9b88af6bc2c205747`.
- **Review note:** The route can read/update platform updater state and restore a downloaded installer path, but the owning method returns before the updater call when `kReleaseMode` is false. This test configuration cannot independently read the release updater’s artifact/record; R10 also prohibits release app execution. No physical readback is claimed.

### 72. `AUX-056.restart` — MISSING

- **Action:** `TRACE_EXACT_ROUTE_THEN_AUTHOR_WITNESS_OR_REFER_SPECIFIC_DEFECT`; execution `NOT_RUN`.
- **Candidate/source:** `lib/app_split_02.dart`; selector/route: shell startup update check and restored downloaded installer path
- **Source revision:** `ca70c8a96c23209604fcbdfbe91495d8e868286a`; current source SHA-256: `38ec679771fe2648983ddcb7e75081891f64ff98d943b1f9b88af6bc2c205747`.
- **Review note:** The UI requests `getDownloadedInstallerPath(update)` on startup, but `kReleaseMode` blocks the path in test mode. Existing installer handoff coverage exercises Settings and a fresh service/store, not a fresh release `MainShell`; proving this shell startup route requires release/app execution prohibited by R10.

### 73. `AUX-056.retry_idempotency` — MISSING

- **Action:** `TRACE_EXACT_ROUTE_THEN_AUTHOR_WITNESS_OR_REFER_SPECIFIC_DEFECT`; execution `NOT_RUN`.
- **Candidate/source:** `lib/app_split_02.dart`; selector/route: `_checkingForUpdate` in-flight guard around release-only update check
- **Source revision:** `ca70c8a96c23209604fcbdfbe91495d8e868286a`; current source SHA-256: `38ec679771fe2648983ddcb7e75081891f64ff98d943b1f9b88af6bc2c205747`.
- **Review note:** Source has an overlap guard, then clears or restores installer state from the check result. No test-mode seam can enter this branch (`kReleaseMode == false`), so replay count and updater side effects cannot be observed without release execution. Keep open; no retry/idempotency result is inferred from source alone.

### 74. `AUX-067.sync` — MISSING

- **Action:** `TRACE_EXACT_ROUTE_THEN_AUTHOR_WITNESS_OR_REFER_SPECIFIC_DEFECT`; execution `NOT_RUN`.
- **Candidate/source:** `lib/core/sync_unified/direct_sync_transport_adapter.dart`; selector/route: Host `syncNow` → `_startHostListener` → listener failure/stop restart → Host peer endpoint
- **Source revision:** `ca70c8a96c23209604fcbdfbe91495d8e868286a`; current source SHA-256: `69a974a0f5498870b5ac72ee86f0e38696b6bb88540d4fd4d84af47d763182a4`.
- **Review note:** Existing `test/runtime_audit_t01c_m03_w2_direct_host_failure_atomicity_test.dart` observes ICE failure followed by signaling listener recovery and checks business/queue preimages. It does not establish successful peer sync after listener recreation: the test has no controllable WebRTC peer/session, and the app transport manager is concrete. Keep MISSING for post-restart sync; witness SHA-256 `346ca061ca1bbf68aac9c88b07ad7eb02ed7ceda6fe271ad0db11a782f76d82e`.

### 75. `AUX-070.concurrency` — MISSING

- **Action:** `TRACE_EXACT_ROUTE_THEN_AUTHOR_WITNESS_OR_REFER_SPECIFIC_DEFECT`; execution `NOT_RUN`.
- **Candidate/source:** `lib/features/settings/settings_page_backup.dart`; selector/route: backup import completion → `_publishImportedSnapshotToDirectIfNeeded`
- **Source revision:** `ca70c8a96c23209604fcbdfbe91495d8e868286a`; current source SHA-256: `4c1a36a9729f3410db2613dc079a3376ee13b51b2a10c7dabe3b8b2a049eb35c`.
- **Review note:** Import awaits Direct publication before health verification. No witness overlaps import/restore publication with an already active Host publication or pending Client push, and there is no injectable Direct transport at this UI call site. Establishing concurrency requires a controllable Direct peer route; no live service or app execution is allowed. No concurrent outcome is claimed.

### 76. `AUX-070.cross_module` — MISSING

- **Action:** `TRACE_EXACT_ROUTE_THEN_AUTHOR_WITNESS_OR_REFER_SPECIFIC_DEFECT`; execution `NOT_RUN`.
- **Candidate/source:** `lib/features/settings/settings_page_backup.dart`; selector/route: selected backup import → Direct Host snapshot publication → receiving Direct Client
- **Source revision:** `ca70c8a96c23209604fcbdfbe91495d8e868286a`; current source SHA-256: `4c1a36a9729f3410db2613dc079a3376ee13b51b2a10c7dabe3b8b2a049eb35c`.
- **Review note:** The route invokes publication after import, but no current candidate drives backup import and independently reads the receiving Client’s resulting snapshot. Existing M03 snapshot witnesses concern setup/rebuild paths, not this import-triggered handoff. Exact Host+Direct configuration and an observable receiving Client are required; this boundary remains open.

### 77. `AUX-070.retry_idempotency` — MISSING

- **Action:** `TRACE_EXACT_ROUTE_THEN_AUTHOR_WITNESS_OR_REFER_SPECIFIC_DEFECT`; execution `NOT_RUN`.
- **Candidate/source:** `lib/features/settings/settings_page_backup.dart`; selector/route: repeated restore of the same selected backup and Direct publication
- **Source revision:** `ca70c8a96c23209604fcbdfbe91495d8e868286a`; current source SHA-256: `4c1a36a9729f3410db2613dc079a3376ee13b51b2a10c7dabe3b8b2a049eb35c`.
- **Review note:** No witness replays a selected backup import and observes the cardinality/state of Direct publication at a receiving Client. The code path reaches concrete post-import publication, with no UI-level publication identity exposed for a deterministic duplicate-effect oracle. No replay contract is inferred; keep open.

### 78. `AUX-075.cross_module` — MISSING

- **Action:** `TRACE_EXACT_ROUTE_THEN_AUTHOR_WITNESS_OR_REFER_SPECIFIC_DEFECT`; execution `NOT_RUN`.
- **Candidate/source:** `lib/features/settings/settings_page_sync_monitoring.dart`; selector/route: Settings monitoring load/refresh → legacy Direct link repair → refreshed device list
- **Source revision:** `ca70c8a96c23209604fcbdfbe91495d8e868286a`; current source SHA-256: `73c54d4e6bc38289938c10b65672df64da9531684af163b87817f1d0969ca614`.
- **Review note:** `test/runtime_audit_t01c_m03_w3_direct_repair_retry_identity_test.dart` covers service-level repair and replay via loopback HTTP, but not the Settings monitoring load/refresh consumer or its refreshed device list. The widget test requires a configured local control plane plus local Host registry setup; no current candidate proves that full cross-module handoff. Keep MISSING; service witness SHA-256 `55608b9d1b872cbb9dd651fd4b3628116a3a982b4d02455fab94b57f384fc7d1`.

### 79. `AUX-076.sync` — MISSING

- **Action:** `TRACE_EXACT_ROUTE_THEN_AUTHOR_WITNESS_OR_REFER_SPECIFIC_DEFECT`; execution `NOT_RUN`.
- **Candidate/source:** `lib/features/settings/settings_page_sync_monitoring.dart`; selector/route: Direct device refresh → `_adoptDirectRegistryDevices` → persisted Host Registry
- **Source revision:** `ca70c8a96c23209604fcbdfbe91495d8e868286a`; current source SHA-256: `73c54d4e6bc38289938c10b65672df64da9531684af163b87817f1d0969ca614`.
- **Review note:** Existing `test/runtime_audit_t01c_m03_w1_direct_monitoring_failure_atomicity_test.dart` covers failed registry persistence and no partial local row, not successful sync/publication of adopted/refreshed registry data to a Direct peer. The monitoring consumer writes locally; no outbound sync result is currently observable in the candidate. Keep MISSING; witness SHA-256 `e06d71436c8879b9612ae4f39c47fa440b33a88f8cfa1955e0c37cf072581404`.

### 80. `AUX-077.concurrency` — MISSING

- **Action:** `TRACE_EXACT_ROUTE_THEN_AUTHOR_WITNESS_OR_REFER_SPECIFIC_DEFECT`; execution `NOT_RUN`.
- **Candidate/source:** `lib/features/settings/settings_page_sync_pairing_actions.dart`; selector/route: mounted Settings pairing countdown timer and periodic Direct pairing status refresh
- **Source revision:** `ca70c8a96c23209604fcbdfbe91495d8e868286a`; current source SHA-256: `3035747cceb99eca1467e79dab5a1f9460a4118eaf23d129b627c650ceb2c851`.
- **Review note:** The page starts a one-second countdown and gates Direct status checks by elapsed time. There is no injected clock/timer or pairing-status client at the widget seam; overlap with expiry, consumption, refresh, and page disposal cannot be asserted deterministically using the current candidate without waiting on the mounted page and configured service. No timer execution was performed; keep open.

## Resume point after batch 4, slice 2

R10 IDs 71–80 are source-traced and their evidence boundaries are documented above; no status was promoted and no tests ran. Next R10 assignment is sequence 81. Continue in assignment order, keeping every commit tagged `[skip ci]` and every execution `NOT_RUN`.

## Batch 5 — IDs 81–90

### 81. `AUX-077.cross_module` — MISSING

- **Action:** `TRACE_EXACT_ROUTE_THEN_AUTHOR_WITNESS_OR_REFER_SPECIFIC_DEFECT`; execution `NOT_RUN`.
- **Candidate/source:** `lib/features/settings/settings_page_sync_pairing_actions.dart`; selector/route: countdown timer → Direct pairing status result → Settings pairing UI state
- **Source revision:** `ca70c8a96c23209604fcbdfbe91495d8e868286a`; current source SHA-256: `3035747cceb99eca1467e79dab5a1f9460a4118eaf23d129b627c650ceb2c851`.
- **Review note:** The timer refreshes status and mutates pairing UI state, but no current candidate drives this mounted Settings route through a consumed/expired response and checks the resulting UI. Pairing service tests do not cover this UI consumer; keep open.

### 82. `AUX-077.failure_atomicity` — MISSING

- **Action:** `TRACE_EXACT_ROUTE_THEN_AUTHOR_WITNESS_OR_REFER_SPECIFIC_DEFECT`; execution `NOT_RUN`.
- **Candidate/source:** `lib/features/settings/settings_page_sync_pairing_actions.dart`; selector/route: periodic Direct pairing status failure while a code remains valid
- **Source revision:** `ca70c8a96c23209604fcbdfbe91495d8e868286a`; current source SHA-256: `3035747cceb99eca1467e79dab5a1f9460a4118eaf23d129b627c650ceb2c851`.
- **Review note:** No candidate injects a status request failure while the countdown is mounted and independently checks that the active pairing code and stored expiry remain unchanged. Current timer/status client has no injected clock seam; no timer execution was performed. Keep open.

### 83. `SYS-028.retry_idempotency` — PARTIAL

- **Action:** `TRACE_EXACT_ROUTE_THEN_AUTHOR_WITNESS_OR_REFER_SPECIFIC_DEFECT`; execution `NOT_RUN`.
- **Candidate/source:** `test/runtime_audit_t01c_m03_backup_now_replay_test.dart`; selector/route: Settings “Create backup now” → repeat same manual backup intent → independent artifact-directory listing
- **Source revision:** `ca70c8a96c23209604fcbdfbe91495d8e868286a`; current witness SHA-256: `3ca7186f64a47e8301062d2ca9ba69aa67e006e1c488a717858fbf7584c1d7f9`.
- **Review note:** Added an unrun local-only candidate that performs the same manual backup twice with distinct timestamp slots and independently lists two `.vtb` artifacts, checking both returned paths remain readable. This documents duplicate artifact effects; the button exposes no stable request identity or deduplication contract. Keep PARTIAL and execution NOT_RUN.

### 84. `AUX-010.cross_module` — MISSING

- **Action:** `TRACE_EXACT_ROUTE_THEN_AUTHOR_WITNESS_OR_REFER_SPECIFIC_DEFECT`; execution `NOT_RUN`.
- **Candidate/source:** `lib/app_split_01.dart`; selector/route: application startup → store initialize/hydrate → startup UI
- **Source revision:** `ca70c8a96c23209604fcbdfbe91495d8e868286a`; current source SHA-256: `8aa77b5851a2752a766fe45d9a374ef0c13da8e0a4a4db954c7ae54b5302dea9`.
- **Review note:** Existing startup witnesses assert the initialization call order and store failure boundaries but do not mount the owning startup UI and verify hydrated state is consumed by the destination module. App startup execution is disallowed; keep the cross-module result MISSING.

### 85. `AUX-010.normal` — MISSING

- **Action:** `TRACE_EXACT_ROUTE_THEN_AUTHOR_WITNESS_OR_REFER_SPECIFIC_DEFECT`; execution `NOT_RUN`.
- **Candidate/source:** `test/runtime_audit_startup_background_test.dart`; selector/route: `_initializeApp` and post-login startup ordering
- **Source revision:** `ca70c8a96c23209604fcbdfbe91495d8e868286a`; current witness SHA-256: `82fa7a074ae96e05892d562d3b1196844ad9dcbd061879811804041c27616fb6`.
- **Review note:** This existing witness reads Dart source text and checks call order only. The separate W18 startup test covers corrupt-database fail-closed/retry behavior, not a successful full application startup and hydration. No normal startup behavior was executed; keep MISSING.

### 86. `AUX-010.physical_reads_writes` — PARTIAL

- **Action:** `TRACE_EXACT_ROUTE_THEN_AUTHOR_WITNESS_OR_REFER_SPECIFIC_DEFECT`; execution `NOT_RUN`.
- **Candidate/source:** `test/runtime_audit_w18_database_startup_behavior_test.dart`; selector/route: corrupt SQLite startup fails closed, then concurrent retry initializes authoritative database once
- **Source revision:** `ca70c8a96c23209604fcbdfbe91495d8e868286a`; current witness SHA-256: `71d240739c82f9494b831588bb9d0472de325b9cd5ddc6d1ca941c4c2c07ef63`.
- **Review note:** Existing local test independently reads the corrupt SQLite file and `migration_runs` after recovery, and asserts three concurrent retries share one completed fresh migration. It covers startup physical state under failure/recovery, not the ordinary app-owned hydration path. Keep PARTIAL; NOT_RUN.

### 87. `AUX-010.restart` — MISSING

- **Action:** `TRACE_EXACT_ROUTE_THEN_AUTHOR_WITNESS_OR_REFER_SPECIFIC_DEFECT`; execution `NOT_RUN`.
- **Candidate/source:** `lib/app_split_01.dart`; selector/route: fresh application start after durable store initialization
- **Source revision:** `ca70c8a96c23209604fcbdfbe91495d8e868286a`; current source SHA-256: `8aa77b5851a2752a766fe45d9a374ef0c13da8e0a4a4db954c7ae54b5302dea9`.
- **Review note:** Startup source invokes initialize and hydration, but current M03 candidates do not close a successfully initialized app/store and launch a fresh application instance to read its state. R10 prohibits application execution; database-level reopen tests do not establish the app startup consumer. Keep MISSING.

### 88. `AUX-023.failure_atomicity` — MISSING

- **Action:** `TRACE_EXACT_ROUTE_THEN_AUTHOR_WITNESS_OR_REFER_SPECIFIC_DEFECT`; execution `NOT_RUN`.
- **Candidate/source:** `lib/features/admin/admin_subscribers_page_split_01.dart`; selector/route: confirmed reset dialog → `createAdminPasswordReset` → result handling
- **Source revision:** `ca70c8a96c23209604fcbdfbe91495d8e868286a`; current source SHA-256: `d758bb66bc5a7f07ea02560d4009bba8332e773fb0c60d51bfacb2412f0d5820`.
- **Review note:** Existing M03 password-reset candidate covers concurrent requests, invalid account boundary and successful response; none injects a post-submit server failure and independently checks the prior reset credential/control-plane state. A remote durable preimage cannot be observed without an isolated service contract; keep MISSING.

### 89. `AUX-024.cross_module` — MISSING

- **Action:** `TRACE_EXACT_ROUTE_THEN_AUTHOR_WITNESS_OR_REFER_SPECIFIC_DEFECT`; execution `NOT_RUN`.
- **Candidate/source:** `lib/core/sync_unified/unified_auto_sync_controller.dart`; selector/route: automatic LAN Client tick → failed queue retry → LAN engine sync result
- **Source revision:** `ca70c8a96c23209604fcbdfbe91495d8e868286a`; current source SHA-256: `342a02312f9f46907564649cadb79000afb80d4e0d9d5966dae968ee24b5d09f`.
- **Review note:** Existing `runtime_audit_startup_background_test.dart` checks the controller source contract, but no scoped candidate here drives a configured LAN Host/Client path and independently reads the receiving state after the automatic tick. No LAN service was contacted and no app/controller was executed; keep MISSING.

### 90. `AUX-025.cross_module` — PARTIAL

- **Action:** `TRACE_EXACT_ROUTE_THEN_AUTHOR_WITNESS_OR_REFER_SPECIFIC_DEFECT`; execution `NOT_RUN`.
- **Candidate/source:** `test/runtime_audit_t01c_m03_w1_auto_direct_sync_concurrency_test.dart`; selector/route: automatic Direct Client tick and post-bootstrap retry
- **Source revision:** `ca70c8a96c23209604fcbdfbe91495d8e868286a`; current witness SHA-256: `2a4f175a65bd43bd8573bdc398d7be37c49ce4b8a230834b08032bfd2adc2247`.
- **Review note:** The candidate exercises automatic controller start, Direct ICE failure, and later retry, while the Direct Host endpoint candidate independently checks an applied Client command and durable sync event. No candidate joins the automatic controller to a distinct receiving Host/Client data readback; keep PARTIAL for the cross-module consumer result.

## Resume point after batch 5

R10 IDs 81–90 are source-traced; one local-only backup replay witness was added but not run. No requirement was accepted. Next R10 assignment is sequence 91. Continue in order; all execution remains `NOT_RUN`.

## Batch 6 — IDs 91–100

### 91. `AUX-025.invalid_boundary` — MISSING

- **Action:** `TRACE_EXACT_ROUTE_THEN_AUTHOR_WITNESS_OR_REFER_SPECIFIC_DEFECT`; execution `NOT_RUN`.
- **Candidate/source:** `lib/core/sync_unified/unified_auto_sync_controller.dart`; selector/route: Direct Client tick gates (active transport, enabled, configured, role, running/disposed)
- **Source revision:** `ca70c8a96c23209604fcbdfbe91495d8e868286a`; current source SHA-256: `342a02312f9f46907564649cadb79000afb80d4e0d9d5966dae968ee24b5d09f`.
- **Review note:** The source contains precondition returns, but current automatic Direct witnesses exercise bootstrap failure/retry, not each invalid setting/role boundary with independent durable queue/transport readback. No invalid-boundary outcome is claimed from source text alone.

### 92. `AUX-025.physical_reads_writes` — PARTIAL

- **Action:** `TRACE_EXACT_ROUTE_THEN_AUTHOR_WITNESS_OR_REFER_SPECIFIC_DEFECT`; execution `NOT_RUN`.
- **Candidate/source:** `test/runtime_audit_t01c_m03_w1_auto_direct_sync_failure_atomicity_test.dart`; selector/route: automatic Direct ICE failure and local queue/product preimage readback
- **Source revision:** `ca70c8a96c23209604fcbdfbe91495d8e868286a`; candidate source SHA-256 is recorded in the existing Batch 2 row for `AUX-025.failure_atomicity`.
- **Review note:** Existing witness independently compares queue and product preimages after failure before peer push/ACK. This establishes a local no-mutation boundary for the tested bootstrap failure, not physical peer-side state after a real transport error. Keep PARTIAL.

### 93. `AUX-025.retry_idempotency` — PARTIAL

- **Action:** `TRACE_EXACT_ROUTE_THEN_AUTHOR_WITNESS_OR_REFER_SPECIFIC_DEFECT`; execution `NOT_RUN`.
- **Candidate/source:** `test/runtime_audit_t01c_m03_w1_auto_direct_sync_concurrency_test.dart`; selector/route: automatic Direct ICE failure → second controller start retry
- **Source revision:** `ca70c8a96c23209604fcbdfbe91495d8e868286a`; candidate SHA-256: `2a4f175a65bd43bd8573bdc398d7be37c49ce4b8a230834b08032bfd2adc2247`.
- **Review note:** Candidate observes one failed bootstrap followed by a later second ICE request. It does not submit the same business command twice and read receiver-side deduplication/cardinality; automatic sync has no stable operation identity at this controller seam. Keep PARTIAL.

### 94. `AUX-042.concurrency` — MISSING

- **Action:** `TRACE_EXACT_ROUTE_THEN_AUTHOR_WITNESS_OR_REFER_SPECIFIC_DEFECT`; execution `NOT_RUN`.
- **Candidate/source:** `lib/features/maintenance/diagnostics_page.dart`; selector/route: diagnostics Verify audit integrity button → `_verifyAuditIntegrity`
- **Source revision:** `ca70c8a96c23209604fcbdfbe91495d8e868286a`; current source SHA-256: `af6199d11627339a9c22085371d4f3ec2527942861665ae39ce364d237430165`.
- **Review note:** No current witness overlaps two integrity-verification actions and asserts both outcomes against a stable audit-chain snapshot. The page has a concrete UI action but no dedicated injectable verifier seam; no concurrency result is evidenced.

### 95. `AUX-042.failure_atomicity` — MISSING

- **Action:** `TRACE_EXACT_ROUTE_THEN_AUTHOR_WITNESS_OR_REFER_SPECIFIC_DEFECT`; execution `NOT_RUN`.
- **Candidate/source:** `lib/features/maintenance/diagnostics_page.dart`; selector/route: audit integrity verification failure/result presentation
- **Source revision:** `ca70c8a96c23209604fcbdfbe91495d8e868286a`; current source SHA-256: `af6199d11627339a9c22085371d4f3ec2527942861665ae39ce364d237430165`.
- **Review note:** No candidate injects a verification read/write fault and independently confirms the audit chain remains unchanged and usable. Existing source only shows result messaging and calls the logging integrity verifier; transaction/fault boundary is not observed. Keep MISSING; refer any source defect to central architecture.

### 96. `SYS-002.sync` — MISSING

- **Action:** `TRACE_EXACT_ROUTE_THEN_AUTHOR_WITNESS_OR_REFER_SPECIFIC_DEFECT`; execution `NOT_RUN`.
- **Candidate/source:** `lib/data/app_store_backup_recovery_import.dart`; selector/route: selected-section import completion → Settings Direct snapshot publication
- **Source revision:** `ca70c8a96c23209604fcbdfbe91495d8e868286a`; current source SHA-256: `8c4a34c0df3468bc8aa07a0b9a96faa2205a5bb82813fe461ef14f73e5438193`.
- **Review note:** Import supports selected sections, and the Settings flow invokes a separate Direct publication helper after local import. No candidate observes a receiving Direct Client’s synchronized selected-section result; existing selected-import replay coverage reads only local SQLite. Cross-module sync remains unproven.

### 97. `SYS-003.retry_idempotency` — MISSING

- **Action:** `TRACE_EXACT_ROUTE_THEN_AUTHOR_WITNESS_OR_REFER_SPECIFIC_DEFECT`; execution `NOT_RUN`.
- **Candidate/source:** `lib/data/app_store_backup_recovery_merge.dart`; selector/route: merge backup contract versus selected-section import UI
- **Source revision:** `ca70c8a96c23209604fcbdfbe91495d8e868286a`; current source SHA-256: `5dc6caf3ecabec273574bd6def762d74e42b800d0dbc209860fb2f15beb1deeb`.
- **Review note:** The requirement source itself notes that merge is not proven as a separate action and verified UI imports selected sections. No distinct merge UI/route exists in the cited evidence, so replay cardinality for a merge intent has no owning action to drive. Keep MISSING pending central scope/route clarification; do not reinterpret selected import as merge.

### 98. `SYS-005.normal` — MISSING

- **Action:** `TRACE_EXACT_ROUTE_THEN_AUTHOR_WITNESS_OR_REFER_SPECIFIC_DEFECT`; execution `NOT_RUN`.
- **Candidate/source:** `lib/features/settings/settings_page_backup.dart`; selector/route: Recover existing business data via Direct → `recoverStoreData`
- **Source revision:** `ca70c8a96c23209604fcbdfbe91495d8e868286a`; current source SHA-256: `4c1a36a9729f3410db2613dc079a3376ee13b51b2a10c7dabe3b8b2a049eb35c`.
- **Review note:** Existing `test/runtime_audit_t01c_m03_w1_direct_recovery_retry_test.dart` covers repeat denied claims and unchanged local identity, not a successful recovery manifest/chunk transfer and restored business data. No live Direct service or receiving route was used; keep MISSING.

### 99. `SYS-005.physical_reads_writes` — MISSING

- **Action:** `TRACE_EXACT_ROUTE_THEN_AUTHOR_WITNESS_OR_REFER_SPECIFIC_DEFECT`; execution `NOT_RUN`.
- **Candidate/source:** `lib/features/settings/settings_page_backup.dart`; selector/route: Direct business-data recovery → independent persisted SQLite readback
- **Source revision:** `ca70c8a96c23209604fcbdfbe91495d8e868286a`; current source SHA-256: `4c1a36a9729f3410db2613dc079a3376ee13b51b2a10c7dabe3b8b2a049eb35c`.
- **Review note:** The only current M03 recovery witness checks that a denied recovery claim leaves identity unchanged. It does not produce recovered business rows or independently query the post-recovery SQLite tables. Keep MISSING; no production/remote data was accessed.

### 100. `SYS-005.restart` — MISSING

- **Action:** `TRACE_EXACT_ROUTE_THEN_AUTHOR_WITNESS_OR_REFER_SPECIFIC_DEFECT`; execution `NOT_RUN`.
- **Candidate/source:** `lib/features/settings/settings_page_backup.dart`; selector/route: successful Direct recovery → close/reopen durable store → verify recovered business data
- **Source revision:** `ca70c8a96c23209604fcbdfbe91495d8e868286a`; current source SHA-256: `4c1a36a9729f3410db2613dc079a3376ee13b51b2a10c7dabe3b8b2a049eb35c`.
- **Review note:** No successful recovery witness exists to reopen. The denied-claim test asserts no mutation in the same service instance, so it cannot establish recovered data persistence across restart. Keep MISSING; live Direct recovery is prohibited.

## Resume point after batch 6

R10 IDs 91–100 are traced; the remaining exact evidence gaps are listed per requirement above. No tests ran, no CI results were processed, and no central ledger or application source was edited. Next assignment is sequence 101.

## Batch 7 — IDs 101–111

### 101. `SYS-005.sync` — MISSING

- **Action:** `TRACE_EXACT_ROUTE_THEN_AUTHOR_WITNESS_OR_REFER_SPECIFIC_DEFECT`; execution `NOT_RUN`.
- **Candidate/source:** `lib/features/settings/settings_page_backup.dart`; selector/route: recover existing business data via Direct → snapshot transfer and local apply
- **Source revision:** `ca70c8a96c23209604fcbdfbe91495d8e868286a`; current source SHA-256: `4c1a36a9729f3410db2613dc079a3376ee13b51b2a10c7dabe3b8b2a049eb35c`.
- **Review note:** The only current Direct recovery candidate covers denied claims with no local identity mutation. It does not observe successful snapshot transfer or a receiving store’s selected business rows; no live Direct endpoint was contacted. Keep MISSING.

### 102. `SYS-013.sync` — PARTIAL

- **Action:** `TRACE_EXACT_ROUTE_THEN_AUTHOR_WITNESS_OR_REFER_SPECIFIC_DEFECT`; execution `NOT_RUN`.
- **Candidate/source:** `lib/features/settings/settings_page_sync_configuration.dart`; selector/route: LAN pairing configuration and Client claim setup
- **Source revision:** `ca70c8a96c23209604fcbdfbe91495d8e868286a`; current source SHA-256: `b8f9eac23ffba0ac3924cbe8186c645a20e6d3460173d326aa2a29b5533ce4d3`.
- **Review note:** `test/runtime_audit_t01c_m03_w1_lan_pairing_empty_code_boundary_test.dart` drives the real LAN claim service through loopback and independently checks identity/settings remain unchanged after rejected blank code. It does not establish successful LAN pairing/sync to a distinct Host. Keep PARTIAL; witness SHA-256 `7555714621c775ee4e2b412e769f653a694d38c6848b8b419ff347e7be235575`.

### 103. `SYS-014.invalid_boundary` — PARTIAL

- **Action:** `TRACE_EXACT_ROUTE_THEN_AUTHOR_WITNESS_OR_REFER_SPECIFIC_DEFECT`; execution `NOT_RUN`.
- **Candidate/source:** `test/runtime_audit_t01c_m03_w1_direct_pairing_provisional_rollback_test.dart`; selector/route: rejected Direct claim leaves pre-claim identity and settings unchanged
- **Source revision:** `ca70c8a96c23209604fcbdfbe91495d8e868286a`; candidate SHA-256: `6a023a344c99b5b26eead2d2ca9ba69aa67e006e1c488a717858fbf7584c1d7f9`.
- **Review note:** The existing unrun witness drives an invalid Direct claim response and independently compares pre/post identity and Direct settings. This covers the invalid claim boundary, not every malformed Direct setup setting/transport error. Keep PARTIAL; execution NOT_RUN.

### 104. `SYS-014.normal` — PARTIAL

- **Action:** `TRACE_EXACT_ROUTE_THEN_AUTHOR_WITNESS_OR_REFER_SPECIFIC_DEFECT`; execution `NOT_RUN`.
- **Candidate/source:** `test/runtime_audit_t01c_m03_w1_direct_setup_success_flow_test.dart`; selector/route: Sync Setup Direct claim → initial snapshot manifest/chunk relay → Client store state
- **Source revision:** `ca70c8a96c23209604fcbdfbe91495d8e868286a`; candidate SHA-256: `e9667ffc57098fb834c74fa60810c6ede59477c2ab518229f6940cfdb36ac524`.
- **Review note:** This unrun scoped UI witness performs successful Direct setup against a loopback receiver, relays a Host snapshot to a fresh Client fixture and verifies imported data/settings. It covers Direct pairing normal path, but actual remote provider and end-to-end WebRTC are simulated. Keep PARTIAL.

### 105. `SYS-014.permissions` — MISSING

- **Action:** `TRACE_EXACT_ROUTE_THEN_AUTHOR_WITNESS_OR_REFER_SPECIFIC_DEFECT`; execution `NOT_RUN`.
- **Candidate/source:** `lib/features/settings/settings_page_sync_configuration.dart`; selector/route: Sync Settings save/connect/pair permission boundary
- **Source revision:** `ca70c8a96c23209604fcbdfbe91495d8e868286a`; current source SHA-256: `b8f9eac23ffba0ac3924cbe8186c645a20e6d3460173d326aa2a29b5533ce4d3`.
- **Review note:** No explicit pairing permission contract or restricted actor policy is linked for this settings action. Existing setup witnesses run the normal owner route and do not define an unauthorized actor outcome. Keep MISSING for central policy review; do not invent a permission rule.

### 106. `SYS-014.retry_idempotency` — MISSING

- **Action:** `TRACE_EXACT_ROUTE_THEN_AUTHOR_WITNESS_OR_REFER_SPECIFIC_DEFECT`; execution `NOT_RUN`.
- **Candidate/source:** `lib/features/settings/settings_page_sync_configuration.dart`; selector/route: repeat Direct setup/pair claim with same pairing intent
- **Source revision:** `ca70c8a96c23209604fcbdfbe91495d8e868286a`; current source SHA-256: `b8f9eac23ffba0ac3924cbe8186c645a20e6d3460173d326aa2a29b5533ce4d3`.
- **Review note:** Existing concurrency witness covers overlapping UI submission, and invalid-claim witness covers an HTTP rejection; neither replays a successfully consumed code and checks stable identity/device cardinality after uncertain commit. No approved replay policy or stable request identity is exposed. Keep open.

### 107. `SYS-014.sync` — PARTIAL

- **Action:** `TRACE_EXACT_ROUTE_THEN_AUTHOR_WITNESS_OR_REFER_SPECIFIC_DEFECT`; execution `NOT_RUN`.
- **Candidate/source:** `test/runtime_audit_t01c_m03_w1_direct_setup_success_flow_test.dart`; selector/route: Direct setup relay and snapshot import to Client
- **Source revision:** `ca70c8a96c23209604fcbdfbe91495d8e868286a`; candidate SHA-256: `e9667ffc57098fb834c74fa60810c6ede59477c2ab518229f6940cfdb36ac524`.
- **Review note:** The existing candidate verifies that a fresh Client receives the Host snapshot during Direct setup and persists paired settings. It uses loopback relay simulation rather than an actual peer session; keep PARTIAL and NOT_RUN.

### 108. `SYS-017.cross_module` — PARTIAL

- **Action:** `TRACE_EXACT_ROUTE_THEN_AUTHOR_WITNESS_OR_REFER_SPECIFIC_DEFECT`; execution `NOT_RUN`.
- **Candidate/source:** `lib/core/sync_unified/unified_auto_sync_controller.dart`; selector/route: recovered/retried failed queue item → automatic transport engine → receiving peer
- **Source revision:** `ca70c8a96c23209604fcbdfbe91495d8e868286a`; current source SHA-256: `342a02312f9f46907564649cadb79000afb80d4e0d9d5966dae968ee24b5d09f`.
- **Review note:** Existing queue recovery unit witness checks failed/stale items become pending for the requested target; the Direct automatic bootstrap candidate checks retry after ICE failure. Neither carries that retried item through a receiving LAN/Direct peer and independently reads the receiver’s applied state. Keep PARTIAL.

### 109. `SYS-017.failure_atomicity` — PARTIAL

- **Action:** `TRACE_EXACT_ROUTE_THEN_AUTHOR_WITNESS_OR_REFER_SPECIFIC_DEFECT`; execution `NOT_RUN`.
- **Candidate/source:** `test/runtime_audit_t01c_m03_w1_auto_direct_sync_failure_atomicity_test.dart`; selector/route: failed automatic Direct bootstrap preserves pre-operation local queue/product state
- **Source revision:** `ca70c8a96c23209604fcbdfbe91495d8e868286a`; witness SHA-256 is recorded under `AUX-025.failure_atomicity` in Batch 2.
- **Review note:** The unrun witness independently reads local product/queue preimages after ICE bootstrap failure. Because the injected fault occurs before peer push/acknowledgment, this is not a post-dispatch failure atomicity result. Keep PARTIAL; no central source fix performed.

### 110. `SYS-017.physical_reads_writes` — PARTIAL

- **Action:** `TRACE_EXACT_ROUTE_THEN_AUTHOR_WITNESS_OR_REFER_SPECIFIC_DEFECT`; execution `NOT_RUN`.
- **Candidate/source:** `test/sync_queue_recovery_service_test.dart`; selector/route: retry failed queue item for requested transport target
- **Source revision:** `ca70c8a96c23209604fcbdfbe91495d8e868286a`; current witness SHA-256: `b4fcfdb985f72852999af9d6b10f5ae38e4309f679f6b508685ae699e0306990`.
- **Review note:** The service witness checks queue object transitions and target scoping in memory. It does not independently query the durable SQLite queue before/after the automatic controller retry. Physical storage result remains open; execution NOT_RUN.

### 111. `SYS-017.sync` — PARTIAL

- **Action:** `TRACE_EXACT_ROUTE_THEN_AUTHOR_WITNESS_OR_REFER_SPECIFIC_DEFECT`; execution `NOT_RUN`.
- **Candidate/source:** `lib/core/sync_unified/unified_auto_sync_controller.dart`; selector/route: automatic retry of failed synchronization work
- **Source revision:** `ca70c8a96c23209604fcbdfbe91495d8e868286a`; current source SHA-256: `342a02312f9f46907564649cadb79000afb80d4e0d9d5966dae968ee24b5d09f`.
- **Review note:** Existing evidence establishes local retry eligibility and a later Direct bootstrap attempt, but not successful re-delivery to a LAN/Direct peer after a failure that occurred after dispatch. Keep PARTIAL; both peer transports remain outside this witness.

## M03 R10 assignment completion checkpoint

All 111 M03 rows assigned by `R10_EXECUTION_ASSIGNMENTS.csv` have been source-traced and recorded in this report; none is accepted by this worker, and every execution remains `NOT_RUN`. Rows lacking a scoped behavior witness are kept `MISSING` or `PARTIAL` with the exact route, available candidate, and missing observable boundary recorded. No code or central ledger was modified. No Tests, Analyzer, Build, app, Actions, live service, production data, or CI result was used. All worker commits use `[skip ci]`; no Pull Request was opened.

**Next action / resume point:** Central reviewer should review the remaining open cases, especially release-only shell updater behavior, successful Direct recovery, Direct/LAN post-retry receiver readback, UI timer and monitor integration, permissions policy, and audit-chain fault injection. Continue on `audit/t01c/next/arch-m03-r4` at the current pushed head; do not rerun prior inventory.
