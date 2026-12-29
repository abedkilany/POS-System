
## R17-A01-W3-05 — ACC-017.sync

- **Owner:** A01 W3, coordinated by the A01 architect. Keep the change on the A01 branch; do not modify the central ledger.
- **Scope:** Synchronize fixed-asset creation state for authorized devices in the same company. The `fixed_assets` row and its already-mapped acquisition journal and accounting audit rows are in scope. Depreciation schedule serialization remains a separate operation and is not claimed here.
- **Files and exact changes:**
  - `lib/core/services/local_database_service.dart`: add `fixedAssets: fixed_assets` to both the top-level Phase 8 table registry and the public `LocalDatabaseService.phase8AccountingSnapshotTables` registry.
  - `lib/core/services/local_database_service_impl_02.dart`: include `fixed_assets` in full snapshot replacement deletion order and Phase 8 delta upsert order. Use the existing `updated_at` delta selector and generic primary-key upsert.
  - `lib/core/snapshot/unified_snapshot.dart`: include `fixedAssets` in the `cash_accounting` unified snapshot section.
  - `test/runtime_audit_r17_a01_w3_acc017_sync_test.dart`: exercise create-asset full snapshot serialization, later delta capture, same-company receiver readback, foreign-store rejection, and successful delta application. Execution remains `NOT_RUN`.
- **Existing mappings reused:** `journalEntries` and `accountingAuditLog` remain the authoritative synchronized representations of the acquisition posting and its create audit event; no second journal or audit mapping is introduced.
- **Coordination:** W2-02 separately adds `cheques` to the same Phase 8 registry/catalog/order files. Integrate both non-overlapping collection additions together; preserve both mappings and their tests.
- **Verification restriction:** No test, analyzer, build, application, or Actions execution. Source/test evidence is authored and remains `NOT_RUN` pending central review.

## R17-A01-W2-08 — CSH-012.retry_idempotency (Print cash transaction receipt)

The R17 shared-file ownership manifest does not assign these paths to another
architect. W2 proposes preserving the in-flight per-receipt guard and explicit
later reprint behavior, adding a dispatch result only for the receipt caller,
and asking the operator before repeating an ambiguous spooler request.

| Path | Planned change | Ownership / boundary |
| --- | --- | --- |
| `lib/core/services/print_service.dart` | Add a result-returning receipt path while retaining legacy exception propagation for existing print callers. The receipt path maps a false/exception after dispatch to `unknown`; successful response becomes `accepted`. | A01 implementation; no exclusive cross-architect owner listed. |
| `lib/core/services/cash_receipt_pdf_service.dart` | Return the receipt dispatch result to the indexed UI caller. | A01 implementation; no exclusive cross-architect owner listed. |
| `lib/features/cash/cash_history_panel.dart` | Keep overlapping-tap suppression; after unknown outcome, show uncertainty and require an explicit user choice before retrying; after accepted outcome, label future action Reprint and require confirmation before a separate dispatch. | A01 indexed UI route; no exclusive cross-architect owner listed. |
| `test/runtime_audit_r12_a06_w3_csh012_retry_concurrency_test.dart` | Extend the prior route witness to exercise unknown outcome, explicit retry choice, known acceptance, later explicit reprint, and overlapping-tap suppression with a fake printer. | W2 witness update; no test execution. |

No automatic retry follows an accepted result. A later same-receipt dispatch is
a new intent only after an explicit Reprint confirmation. Test evidence will
remain `NOT_RUN`.
