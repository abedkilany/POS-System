# M03-W3 proposed triage — `AUX-042.concurrency`

- **Central source:** `78c54d9de4556c1e0d3ec93216329c5f79d5f00e`, central `requirements.csv` / `gap-triage.csv`, lane M03-W3.
- **Prior/current:** `PARTIAL / UNRESOLVED` (`HISTORICAL_PAIR_WITHOUT_INDEPENDENT_SIGNOFF`); execution `NOT_RUN`.
- **Proposed:** `PARTIAL / TEST_ONLY`; no acceptance or test-run claim.
- **Indexed route/source:** `02b8cef554d2caf26b485b6813e366963d97ee49`, `lib/features/maintenance/diagnostics_page.dart:185-207` awaits `AuditLogger.verifyIntegrity()` and displays valid/invalid feedback. `lib/core/services/app_logging_service_split_02.dart:117-159` flushes pending records, reads the audit chain in row order, and returns the first invalid row or success.
- **Existing witness:** lane-head file `test/runtime_audit_t01c_m03_w3_integrity_test.dart:107-141`, selector `M03 overlapping diagnostics integrity reads return the same chain result`, full-file SHA-256 `bc2ca27756db8278d9bb05bc8d70d35146cb77a1a67bfd813cac6d630bba3962`. It overlaps two `AuditLogger.verifyIntegrity()` calls, derives expected checked-row count and persisted chain from an independent SQLite query, and compares the ordered before/after durable rows. It does not tap the DiagnosticsPage button for the overlapping case; the normal/invalid UI tests in the same file cover the owner route separately.
- **Rationale:** Existing static evidence directly exercises concurrent calls at the service boundary and compares durable invariants. Scope is narrower than overlapping UI requests, so retain PARTIAL/open and categorize as TEST_ONLY.
