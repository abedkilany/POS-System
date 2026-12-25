# M02-W2 continuation 05

**Branch:** `audit/t01c/next/m02-w2`

**Prior head:** `d0707c300a719c73e39415086d01f53d31d05f7c`

**Agent configuration:** spawned with `gpt-6-luna` / `high`; the runtime provides no separate receipt for independent readback.

**Execution:** all evidence remains `NOT_RUN`.

## MISSING queue triage

The branch-local `M02-remaining.csv` still contains 22 M02-W2 MISSING keys. No new assertion was authored in this pass: the existing deterministic triggers already produce negative failure-divergence candidates for the SET/SEC rows below, and adding more copies would not prove the required successful atomicity or replay behavior. The remaining rows need a behavior change/owner contract or a new deterministic seam.

| Rows | Exact references | Remaining requirement |
| --- | --- | --- |
| `SET-009.failure_atomicity` | `lib/data/app_store_identity_users.dart:73-90`; `test/runtime_audit_t01c_m02_w2_device_name_failure_atomicity_test.dart` | The trigger candidate demonstrates cached device-name mutation before the identity row write fails. Keep open pending rollback/compensation or an owner-approved failure contract. |
| `SET-012.retry_idempotency`, `.failure_atomicity` | `lib/data/app_store_persistence_sync_core_maintenance.dart:343-357`; `lib/data/app_store_persistence_sync_core_dirty_writes.dart:438-477`; `test/runtime_audit_t01c_m02_w2_print_settings_retry_test.dart` | Repeating identical print-profile saves emits two update events; failing the profile write leaves the new print settings cached with the old durable profile. Replay deduplication and rollback/compensation remain undefined. |
| `SET-015.retry_idempotency`, `.failure_atomicity` | `lib/features/settings/settings_page_sections.dart:198-210`; `lib/data/app_store_persistence_sync_core_maintenance.dart:343-357`; `test/runtime_audit_t01c_m02_w2_negative_cash_replay_failure_test.dart` | Repeated policy saves emit duplicate events; a rejected profile write leaves cache and durable policy split. Requires replay and failure contracts or application changes. |
| `SEC-006.failure_atomicity` | `lib/data/app_store_identity_users_credentials_persistence.dart:193-215`; `lib/data/app_store_identity_users.dart:631-639`; `test/runtime_audit_w16_security_accounts_test.dart` | Injected typed-row soft-delete failure leaves the user absent in cache but present in SQLite, with no durable delete event. Requires rollback/compensation or a contract for this failure state. |
| `SEC-009.failure_atomicity` | `lib/data/app_store_identity_users_authentication.dart:451-489`; `lib/data/app_store_identity_users.dart:631-639`; `test/runtime_audit_w16_security_accounts_test.dart` | Injected typed-row soft-delete failure leaves the role absent in cache but present in SQLite, with no durable delete event. Requires rollback/compensation or a contract for this failure state. |
| `SEC-014` all nine axes | `lib/features/security/login_gate_page_methods_01.dart:67-90`; `lib/core/sync_unified/unified_auto_sync_controller.dart:121-132` | The action binds directly to a concrete transport factory with no injectable engine/client. No controlled transport result, failure, overlap, receiver, ACK, or restart postimage is available; its action permission contract also needs owner clarification. Details remain in `continuation-03.md` and `continuation-04.md`. |
| `PRD-024.concurrency` | `lib/features/products/products_page_methods_02.dart:567-590,606-678` | The private whole-snapshot quick-product writer has no serialization or overlap barrier, so deterministic loss/ordering assertions cannot be driven through the existing public route. |
| `BAR-002.retry_idempotency` | `lib/features/barcode/barcode_labels_page.dart:186-219,275-309`; `lib/core/services/barcode_label_pdf_service.dart:119-141` | External print output has no stable request identity, dedupe state, or injected adapter. An approved distinction between replay and a second intentional print is missing. |

This triage does not change the central ledger or worker dispositions. SET-007/SET-014/AUX-061 evidence is not repeated here.
