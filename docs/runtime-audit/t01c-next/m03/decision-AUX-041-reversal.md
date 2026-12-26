# Manager review — AUX-041.reversal

- Tracking owner/lane: M03 / M03-W3.
- Authority: central ownership ledger `78c54d9de4556c1e0d3ec93216329c5f79d5f00e`, `after_status`.
- Current disposition: `MISSING / UNRESOLVED`.
- Worker proposal: `BLOCKED / FUNCTIONAL_DECISION` pending an owner-approved recovery policy.
- Manager review: support the proposed reclassification. The previously recorded Round 01 note cites `SyncDiagnosticsLog.clearSyncTrace`, which is a different operation and does not support this key. The current `app_logs` delete has no identified compensation contract, and existing failure/concurrency cases do not establish reversal behavior.
- Execution: `NOT_RUN`; static source and test review only.

## Evidence checked

- Source revision: `02b8cef554d2caf26b485b6813e366963d97ee49`.
- `lib/features/maintenance/diagnostics_page.dart:171-183` invokes `AppLogger.deleteAll(includeImportant: true)` from the Diagnostics clear action.
- `lib/core/services/app_logging_service_split_01.dart:580-589` flushes pending entries and deletes rows from `app_logs`. The traced route does not archive or restore the removed payload and does not delete `audit_logs`.
- Existing test revision: `27d30414c60a7e55e8e48f15e1553a691e8a29ed`.
- Existing test file: `test/runtime_audit_t01c_m03_diagnostics_test.dart`, SHA-256 `c56a44f023aaf5f6ef4a91b753edcef4b537dd56533366baab9c3fc9ca12af66`.
- Existing selectors cover concurrent clears and a failed delete preserving rows. They do not assert successful reversal, compensation, or an attributable deletion history link.

## Owner decision

Should intentional clearing of technical logs be recoverable through an undo/archive snapshot, or remain irreversible while recording a content-free, attributable deletion event?

- Option A: retain an undo snapshot that can restore deleted diagnostic rows. This preserves recovery but retains potentially sensitive log payloads.
- Option B: permanently remove the payload and record content-free deletion metadata such as time, actor, and count. This avoids retaining deleted contents while preserving accountability.
- Recommendation: Option B unless the owner requires restoration of exact log rows.
- Impact: determines the reversal oracle and whether the current implementation is incomplete for `AUX-041.reversal`.

Until the owner chooses a policy, keep the key open and blocked. No production change or acceptance is proposed by this manager review.
