# R18-A01 system and recovery review

Base: `4efb5d6db6d6b91571378a6703e3dc9b7edb3f9e`  
Worker branch: `audit/t01c/r18/a01-sys`  
Execution: **NOT_RUN** for every key below. No test, analyzer, build, application, or Actions execution was performed.

## Static review

Reviewed the R17 batch-26 triage and owner decisions D06, D07, and D09. D06 governs selected restore semantics and preserving unselected sections; D07 requires same-command replay safety for reset/upload operations and provider reconciliation for ambiguous results. D09 requires receiver/readback for real synchronization, while keeping device-only metadata and secrets local. None of SYS-005, SYS-006, SYS-008, or AUX-070 is explicitly listed under D09. No new remote or provider contract was inferred.

### Per-key dispositions

| Key | Static evidence and conclusion | Open dependency |
| --- | --- | --- |
| `AUX-070.cross_module` | `test/runtime_audit_r17_a05_w1_aux070_cross_module_test.dart:55` restores selected product data, reads the durable SQLite row, and observes that the already-held Direct Host snapshot remains stale. `lib/data/app_store_backup_recovery_import.dart:583-614` emits a new Host generation after each import. | Cache invalidation is owned by A04 and is absent from this witness. No A04 change or completed cache invalidation contract is available in this branch. Keep open. |
| `AUX-070.sync` | `test/runtime_audit_r17_a05_w1_aux070_sync_test.dart:93` exercises Host snapshot manifest/chunk requests, durable Client apply, then a controlled ACK on an already-authenticated in-process peer channel. | It does not establish actual transport/authentication or live peer delivery. Keep the scope explicit; do not claim external sync. |
| `AUX-070.retry_idempotency` | `test/runtime_audit_r17_a05_w1_aux070_retry_idempotency_test.dart:30` records that repeating the same selected restore creates another generation and restore event. `importBackupJson` has no stable operation identity parameter. | The operation lacks a caller-supplied stable restore intent and durable replay receipt. Reusing content as identity would collapse intentionally repeated restores, contrary to the distinction between a retry and a new intent. Keep open pending caller/receipt contract. |
| `SYS-002.retry_idempotency` | `test/runtime_audit_r17_a05_w1_sys002_retry_idempotency_test.dart:46` observes one product row but two restore events/generations on replay. D06 covers selected restore and merge semantics but does not enumerate this retry key. | `importBackupJson` has no request ID or durable replay result. The current API cannot distinguish same-intent retry from a distinct intentional restore. Keep open pending operation identity contract. |
| `SYS-002.sync` | `test/runtime_audit_r17_a05_w1_sys002_sync_test.dart:93` exercises the Host snapshot request route and verifies Client durable rows before controlled ACK. | This is a controlled channel fixture and does not prove external transport or provider delivery. Keep scope limited to the fixture. |
| `SYS-005.normal` | `test/runtime_audit_t01c_r17_a05_w2_sys005_failure_atomicity_test.dart:128` calls Direct recovery against a scripted relay and asserts restored identity/business state. Static source supports a controlled normal-path witness. | External Direct provider/auth/relay remains simulated; any accepted disposition must name that scope. |
| `SYS-005.physical_reads_writes` | R17 central review already reviewed the fixture at `test/runtime_audit_t01c_r17_a05_w2_sys005_failure_atomicity_test.dart:297`; SHA-256 `35a7127dc16c3ec1fc9e4ccce72068d6d10f6653369a1d5e292faf51861d9d87`. Independent SQLite reads cover identity, mirror, API URL, cursor, and product. | Preserve `ACCEPTED_NOT_RUN`; external provider delivery remains simulated. |
| `SYS-005.retry_idempotency` | `test/runtime_audit_t01c_r17_a05_w2_sys005_failure_atomicity_test.dart:731` replays an identical recovery and counts repeated remote effects. | No server-side durable request receipt/replay result exists in the contract exposed to this client. A client request ID alone cannot prove remote idempotency. Keep open. |
| `SYS-005.failure_atomicity` | The failure witness starts at `test/runtime_audit_t01c_r17_a05_w2_sys005_failure_atomicity_test.dart:24`; manifest failure is at line 957. `lib/data/app_store_backup_recovery_import.dart` performs local business/data writes and later writes Host restore generation. | The manifest failure after successful claim leaves recovered identity committed and business data unchanged. No approved partial-recovery or compensation contract exists. Keep open; do not invent rollback of a remote claim. |
| `SYS-005.reversal` | `test/runtime_audit_t01c_r17_a05_w2_sys005_failure_atomicity_test.dart:957` observes the identity/business split after manifest failure. | Recovery compensation/forward repair semantics have no approved contract. Keep open. |
| `SYS-005.restart` | R17 central review already reviewed same-file reopen witness at `test/runtime_audit_t01c_r17_a05_w2_sys005_failure_atomicity_test.dart:539`; same test-file SHA as above. | Preserve `ACCEPTED_NOT_RUN`; this is SQLite reopen, not OS process restart. |
| `SYS-005.sync` | `test/runtime_audit_t01c_r17_a05_w2_sys005_failure_atomicity_test.dart:1138` explicitly exercises a controlled relay without a peer chunk ACK exchange. | Peer ACK/receiver readback is not exposed by this recovery route. Keep open as route/environment dependency. |
| `SYS-006.failure_atomicity` | `test/runtime_audit_t01c_r17_a05_w2_sys005_failure_atomicity_test.dart:1307` covers pre-apply rejection preserving the preimage; line 1438 documents a later cursor commit failure after snapshot data has been applied. | The service has no atomic transaction spanning snapshot apply and cursor commit. Keep the late-failure split open pending an approved contract or implementation. |
| `SYS-006.reversal` | `test/runtime_audit_t01c_r17_a05_w2_sys005_failure_atomicity_test.dart:1627` shows failed Host ACK after the Client snapshot/cursor was applied. | No approved rollback/compensation semantics for a failed peer ACK are defined. Keep open. |
| `SYS-007.retry_idempotency` | `test/runtime_audit_t01c_r17_a05_w2_sys005_failure_atomicity_test.dart:1894` records two reset identities and audit rows after repeating reset. `factoryResetLocalDevice` in `lib/data/app_store_persistence_sync_core_maintenance.dart:4` accepts no operation ID. | D07 requires a stable command ID, but the UI reset and Host wipe responses do not supply one and the reset method has no durable replay receipt. A stable key and retry caller contract are prerequisites. Keep open. |
| `SYS-007.failure_atomicity` | The injected product-write failure is documented in `test/runtime_audit_t01c_r17_a05_w2_sys005_failure_atomicity_test.dart:1761`. Reset rotates/persists identity before `_saveAll`; a late product write can fail afterward. | `factoryResetLocalDevice` does not wrap identity and business-table writes in one transaction. No approved compensation/preimage contract covers this destructive reset. Keep open. |
| `SYS-008.failure_atomicity` | `test/runtime_audit_r17_a05_w3_sys008_failure_atomicity_test.dart:35` demonstrates durable product and rotated identity split on injected failure. | The same reset persistence boundary lacks a transaction/compensation contract. Keep open; this file's existing witness is retained without execution. |

## Evidence integrity

Candidate source hashes read from this revision:

- `test/runtime_audit_r17_a05_w1_aux070_cross_module_test.dart`: `699b483251b22c101a7f509ae19fb13de23bf9d409168ef37760413b67b0477e`
- `test/runtime_audit_r17_a05_w1_aux070_sync_test.dart`: `7c06ea80fb036291ab18bee8f9165daa9ca6c7165321b9624170f74306fd1c39`
- `test/runtime_audit_r17_a05_w1_aux070_retry_idempotency_test.dart`: `cccede658d22352ca957fe682c7cbc861b9e796e2d057d44994cf53f2223e338`
- `test/runtime_audit_r17_a05_w1_sys002_retry_idempotency_test.dart`: `4cc86595ae9924319c6d1b49799386b86a7f6a8746e985cb668ecf757ab618e5`
- `test/runtime_audit_r17_a05_w3_sys008_failure_atomicity_test.dart`: `51d7026bc3ea6362f64fb0c1a430b76273f600109aec19f6bd4038e2621cf329`

No production or test source was changed because the remaining gaps require missing command identity, owner policy, receiver/transport access, or cross-module ownership. All existing witnesses remain source-only and **NOT_RUN**.
