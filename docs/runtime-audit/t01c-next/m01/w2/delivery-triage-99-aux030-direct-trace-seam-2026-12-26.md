# M01-W2 AUX-030 Direct trace seam triage — 2026-12-26

**Current status: MISSING for all four keys. Proposed category: ENVIRONMENT. Execution: NOT_RUN. No acceptance is claimed.**

## Indexed route and source

- Source snapshot: `02b8cef554d2caf26b485b6813e366963d97ee49`; matching source is present at current W2 head `c1cba302b432a9b1dc2035e069ec63bbb76a28b9`.
- Owner route: `lib/features/suppliers/suppliers_page.dart:545-565` saves/updates a supplier and opens the trace dialog only when `activeSyncTransportNormalized == 'direct'`; `:568-612` displays `SyncDiagnosticsLog.lines` and copies `SyncDiagnosticsLog.dump()` to clipboard.
- Trace source: `lib/core/services/sync_diagnostics_log.dart:3-35` stores a static in-memory `ValueNotifier<List<String>>`, caps it at 5,000 lines, and exposes clear/dump. No durable storage or replay request identity is present in this view/copy boundary.
- Existing lane residuals (`delivery-residuals-2026-12-25.json:59-76`) record no deterministic Direct trace producer, no stable replay identity, no safe overlap barrier, no failure injection seam, and no persistent trace contract. Existing tests do not drive this conditional route.

## Per-key next evidence

| Key | Current limitation | Safe isolated witness shape | Missing prerequisite |
|---|---|---|---|
| `AUX-030.retry_idempotency` | A real Direct supplier save depends on a live transport; trace output has no request identity to distinguish replay from a new save. | Use a deterministic fake Direct transport and the owner supplier route; capture exact trace events and independently query supplier/sync rows after replaying the same request identity. | An injectable transport/trace producer plus an owner-approved replay identity/contract. |
| `AUX-030.concurrency` | No test seam holds or orders multiple Direct trace producers, so complete output ordering cannot be observed deterministically. | Gate two fake Direct transport calls, release them in a controlled order, and assert each captured trace/result plus durable supplier/sync state. | An injectable Direct transport and deterministic overlap barrier. |
| `AUX-030.failure_atomicity` | The displayed/copied trace follows supplier persistence; there is no seam to fail the direct trace stage and inspect all affected state. | Fail a fake Direct response at a named stage; query supplier row, sync queue/event and visible trace after the owner route reports the error. | An injectable transport failure point and explicit transaction/trace failure contract. |
| `AUX-030.restart` | The diagnostic trace is process memory and the operation has no stated persistence contract. | Reopen a fresh store/process fixture and assert the owner-approved expected trace availability/absence and supplier state. | An owner decision on whether trace output should survive restart; if persistence is required, a persistence seam. |

Do not substitute a live network, machine clipboard or production service in a unit witness. The required transport seam would involve application code and is not authorized in this T01c review. Keep all rows MISSING / NOT_RUN until that seam and the relevant contract are available; the ENVIRONMENT classification identifies this concrete Direct transport/test seam gap and does not imply acceptance.
