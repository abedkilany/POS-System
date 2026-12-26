# M02-W2 continuation 176 — INV-027 concurrent export candidate

**Candidate commit:** `a289b5dc54821216f35cbcf39cef8f34ea2b596c` on `audit/t01c/closeout/m02/w2`.

**Proposal for manager review:** `INV-027.concurrency` → `ACCEPTED_NOT_RUN / SCOPED_DIRECT_WITNESS`. This is a worker proposal only; central ledger/status unchanged. The test has not been run.

## Exact witness

- Test revision: `a289b5dc54821216f35cbcf39cef8f34ea2b596c`
- Path: `test/runtime_audit_w12_expiry_export_test.dart`
- Selector: `AUD-T01C-W12-026 expiry export checks access and writes restart-safe CSV rows`
- Candidate lines: `25-246`; controlled overlap and all postimage assertions at `208-246`
- Full-file SHA-256: `2b40cce7b80e34f3cd25a6a1f4bee469146ec6687b1ab0e54f0a9a11aada4990`
- Owner route: `lib/features/inventory/inventory_page_split_01.dart:317-341`, Export CSV `IconButton` calls `SqlResultExportService.exportRows`.
- Fixture: phase-5 SQLite AppStore with one product, one warehouse, one received expiry batch (`w12-export-lot`, quantity 4), and an actor with `inventoryView` and `reportsExport`.
- Deterministic overlap: the candidate taps the actual page Export CSV action twice. The existing file-picker method-channel seam holds both `saveFile` calls until both have entered, then releases both. It asserts two independent output files exist and each complete CSV exactly matches the fixture-derived output from the same visible route; the CSV row fields are independently checked against the seeded product and warehouse.
- Independent durable and side-effect assertions: direct SQLite reads capture the batch and `inventory_batch_balances` rows before export. After both held UI actions complete, both full row maps must be unchanged. Counts for `sync_events`, `pending_sync_changes`, and `sync_queue` must also equal their pre-overlap values. This verifies both outputs and the inventory/outbox postimage at the indexed boundary.

No source or production code changed. `git diff --check` passed before commit; no tests, analyzer, build, application, runtime, or Actions were run. Please independently review whether the exact row set and artifact assertions satisfy the central function-axis wording; no result is claimed as observed.
