# M03 W1 production round 63 — Direct pairing replay closure proposal and TEST_ONLY route triage

- Requested model / effort: `gpt-6-luna / high`.
- Runtime assignment: `gpt-6-luna / high`; runtime introspection is unavailable.
- Execution: `NOT_RUN`; no test/analyzer/build/app/Actions command was run.
- Ownership: M03-W1, pinned central ledger `78c54d9de4556c1e0d3ec93216329c5f79d5f00e`.
- Source revision: `02b8cef554d2caf26b485b6813e366963d97ee49`.
- Gap-triage revision: `21992f8889976dc2c9a5988d39f2944eca8e1af2` (`docs/runtime-audit/t01c-next/gap-triage.csv`).

## Closure proposal: AUX-069.retry_idempotency

The pinned central row is `MISSING / NO_WORKER_CLAIM`; the proposed outcome is `ACCEPTED_NOT_RUN` for this narrowly defined supported replay contract, pending independent architect review and central consolidation. No central ledger change is made.

The existing route candidate is `test/runtime_audit_t01c_m03_w1_direct_pairing_single_use_retry_test.dart:18-231`, selector `same used Direct code is rejected after post-claim rollback`. This round adds the direct response-status oracle for the replay: the successful first claim returns 200 and retry of the same one-time code returns 409. The test already asserts exactly two claim attempts, no new snapshot manifest after the rejected retry, and exact runtime/persisted identity and Direct-settings preimages. It exercises actual Sync Setup and a controlled loopback relay after a successful claim followed by injected initial-snapshot failure.

- Candidate test revision: `62ddd8ab78dbe126e1e6ea73e81ce571e34b3779`.
- Test SHA-256: `c1227faa1008fc63793b1124faca29aeb05e90fac1aa726802c221ce706b71fd`.
- Source: `lib/features/settings/sync_setup_page_pairing.dart:170-235` (rollback and retry route), `lib/core/services/direct_control_plane_service_methods_02.dart:25-42` (claim request), `server_api/sync/pairing/claim.js:90-100` (server's single-use 409 contract). Source hashes: `1c2cbbe1f598c61475f1a101dae32cf620a5ee894ca3049967169dba5eda56f0`, `4390e868cae5f5b3054af462459d443a599ab30b208a13c61cbbb9caf3d7cc09`, and `e9f129e66c424edafeb343dcb9a0e1e5f64d6f018c1ed2047a709006fb3b0e8b` respectively.
- Bounded limitation: the loopback server models the repository handler's documented 409 and does not inspect the server database. This is the Client route's replay outcome, not backend persistence certification.

## Remaining TEST_ONLY keys: shared-route blocker triage

Each row below was confirmed against the pinned gap-triage row, which labels it `TEST_ONLY`. Current central status remains `PARTIAL / TEST_ONLY / NOT_RUN`; the existing evidence is not promoted to accepted status.

| Keys | Existing witness and fingerprint | Exact remaining boundary | Result |
|---|---|---|---|
| `AUX-021.restart` | `test/runtime_audit_t01c_m03_w1_admin_subscriber_edit_behavior_test.dart:17-139`; `c7d3b9908332e242a4e2a94487aa0668b7a1acd6c25c9d458937051defb96c3d` | Widget recreation uses the same mutable in-process mock. Durable remote subscriber state across a fresh client/service needs a durable provider or a supported integration seam. | Blocked pending durable backend seam; no assertion-only change. |
| `AUX-025.concurrency`, `AUX-025.sync` | `test/runtime_audit_t01c_m03_w1_auto_direct_sync_concurrency_test.dart:14-58`; `4e05944532fc921f5d4c0159d8aaa71c4ff122230a378a4d069c23d491ce1686`; `test/runtime_audit_direct_host_push_acceptance_test.dart:10-62`; `489d0864c0102ec8c65c767ec0d0af805ae67dc4d097df53a54c6770e472a1f6` | One witness ends at ICE bootstrap; the other invokes the Host endpoint directly. Missing route is controller-to-live-peer push/pull with overlapping work and bounded durable/ACK assertions. | No shared live-peer fixture currently found; hold for route fixture. |
| `AUX-026.cross_module`, `AUX-026.concurrency`, `AUX-027.cross_module`, `AUX-027.restart` | `test/runtime_audit_t01c_m03_w1_local_auto_backup_physical_test.dart:14-59`; `02ef49e561295169360a75b05f40b9593e0328f4f5f7f0379e3a42fd23316198`; `test/runtime_audit_t01c_m03_w1_local_auto_backup_concurrency_test.dart:11-43`; `981a6eed712a69d73933b994b3fa587f66969c2546b4fae4fa29f97b29f8f6f0`; `test/runtime_audit_t01c_m03_w1_google_drive_auto_artifacts_test.dart:14-83`; `9087646653ac62ef12161e558618fe7b940a3fbe98133f3ed16d6af60380e3f8`; `test/runtime_audit_t01c_m03_w1_google_drive_auto_restart_test.dart:14-105`; `04a6da5f34206b0fe9537a6a726300bd3be15621f42b604c17599274b9a01081` | All call `createBackupNow` and bypass `runDueBackup`/after-login due gates. The parent route waits 15 seconds and both due workers use non-injectable `DateTime.now()` thresholds. | Concrete missing-clock-seam blocker already documented in rounds 32 and 61; no production seam is allowed here. |
| `AUX-051.calculation` | `test/runtime_audit_t01c_m03_w1_assistant_pdf_calculation_test.dart:42-131`; `77ea0f1f1584e02760b9d07f19817aca9f6406415b3336ca19877f7188e889f9` | The real report values are asserted before export and the file is checked only for `%PDF-`; no available PDF content extractor establishes that the artifact contains the totals. | Needs a supported artifact-content reader/dependency or equivalent existing test API; none is present in the current project test surface. |
| `AUX-069.cross_module`, `AUX-069.concurrency` | `test/runtime_audit_t01c_m03_w1_direct_setup_success_flow_test.dart:17-146`; `abf4b34acb40115c937402efe8e53096051789e1c8b4b5dfef1e7f779cb1d632`; `test/runtime_audit_t01c_m03_w1_direct_setup_claim_concurrency_test.dart:18-114`; `ba995549c48ea217284d54fb23b4951a8b051a68699f64049871fc3d7a629033` | Success flow sources snapshot from the same fixture; concurrency stops before claim succeeds. Exact remaining evidence needs a distinct Host postimage and an overlap during post-claim snapshot/rollback. | Requires a distinct Host/client route fixture; current separate retry proposal does not close these axes. |

No TEST_ONLY status/category changes are proposed. New requirements, package dependencies, production seams, and test executions are out of scope. The route-level AUX-069 retry proposal above is separate from these ten TEST_ONLY keys.
