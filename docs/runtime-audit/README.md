# Ventio legacy — Test Registry V1.0 / T01

Baseline `02b8cef554d2caf26b485b6813e366963d97ee49` (v1.0.64). Branch `audit/test-registry-v1`. This is an independent verification workstream, not an application repair or release certification.

## Status

T00 file census complete. T01 registry contains 383 F-IDs, 67 R-IDs, and 142 legacy Dart test-source rows. A source scan enumerated 600 explicit `test`/`testWidgets` declarations. The earlier estimate of 615 registrations remains recorded separately. Neither number is runner discovery.

Of the 600 legacy declarations, 249 now have explicit provisional links to function IDs, with the limits of each linked case recorded. These links remain pending review and execution. Overall, 215 of 383 F-IDs have at least one linked test declaration, while 168 have no linked case. A link does not establish adequate coverage. 19 `runtime_audit` test files now have 97 scenario records indexed. All execution remains `NOT_RUN`. No case is accepted as a pass.

## Files and work order

- `registry.json` is the canonical function and risk index. It retains the original masks and records the source declarations, explicit case-to-function links, and review/execution status. Every function still needs evidence-backed mapping, including C/P/A and background triggers.
- `obligations.json` contains 4,596 applicability slots (383 × 12) and 331 residual unknown cells from the final per-ID lists. Group totals match. The detailed W35/T53 versus reported W36/T52 discrepancy remains open. No slot or cell is certified.
- `matrices.json` contains product catalog, pricing, security, barcode, settings, lifecycle, accounting, and report obligations. It is not an exhaustive cross-product or fully verified business-rule set. Exact option values, posting account roles/IDs, table/column sources, every report/grid metric, permission guards, and allowed/prohibited transitions still need reconciliation against the pinned source and business policy.
- `tool/validate_runtime_audit_registry.py` is the structural validation and fail-closed readiness gate. It has not been executed during authoring.

T01a must reconcile the W/T vector against full historical masks and classify all 12 axes per F-ID as REQUIRED or N/A with evidence or reason. Treat components, parents, and aliases as coverage obligations, not count inflation. T01b must review all enumerated legacy declarations and map each relevant assertion to F/R/axis/metric. T01c must write missing behavioral tests, starting with independent oracle fixtures, then service/SQLite integration, Windows employee UI, control-plane, and dual-peer scenarios. There is no fixed test count. Negative, boundary, and pairwise combinations do not replace full combinations of materially interacting financial policies. T02 reviews code and expected values. T03 runs isolated tests only after the agreed Windows execution stage. T04 fixes failures separately after audit review. T05 performs final regression. Main remains untouched and no merge is authorized by this checkpoint.

## Acceptance

Every registered function, route, or trigger needs evidence-backed executed behavioral coverage. Every risk needs a documented disposition with a reproducible case or approved policy evidence. All 331 unknowns and partial marks need individual resolutions, not only an aggregate reduction. Each report number must be traceable from business event through tables and query/cache to UI/export with a separate oracle. Financial checks require exact accounts and reference, currency, date, debit/credit, source entity, reversals, and independent cross-report reconciliation. Balance alone is insufficient. No mandatory FAIL, BLOCKED, or NOT_RUN may remain at final closure. Missing coverage must not be silently recast as N/A, and expected results must not be changed to match defects.

## Isolation and evidence

No real supermarket data, credentials, production PostgreSQL/Drive, or destructive device operation. Windows-only native runtime. Use separate disposable local SQLite profiles and separate test control plane, host/client IDs, network endpoints, and backup folders. Seed through real business paths for workflow tests. Use direct SQL only for clearly labelled setup, failure injection, or read-only independent observation. Capture snapshots before and after operations, failures, and restart. Record tables, rows, journal, outbox, logs, version, role, fixture, expected/actual/diff. Execution status is PASS/FAIL/BLOCKED/NOT_RUN. During code-writing, do not run analyzer, tests, builds, Actions, or the app. No changes to `lib/`, `server_api/`, `database/`, or existing tests in this work.

## Authored behavioral suites

The `test/runtime_audit_*` files cover expense routing and posting, batch allocation and rollback, price tiers and history, financial reports, sale and purchase lifecycle, stock policy, permissions, sale cash settlement/refund, quotation conversion/deletion, delivery-note lifecycle, and posted-sale editing including invoice-line removal, plus ledger-account editing, duplicate-code protection, account-tree cycle prevention, partial credit-expense settlement, purchase-return lifecycle checks, newest-first sale-return cancellation, security identity and role flows, and barcode scanner/label/source contracts. The 97 registry scenario records are selectors and scopes, not runner-discovered counts. Existing declarations remain indexed separately.

All authored scenarios are `NOT_RUN` and pending review. R04 and full receipt retry remain intended defect probes. The catalog registry confirms that brand replacement and deletion are currently blocked by both the manager UI and domain API. The original 331 residual cells, 4,596 applicability slots, unmapped functions and risks, UI/Windows paths, synchronization, concurrency, printing, and report-field/source lineage remain open. The new security and barcode source checks do not exercise widgets, live online registration/recovery, a host/client pair, camera hardware, PDF output, printer output, or the operating-system clipboard. `LEG-098` verifies local owner provisioning only. No closure or runtime pass is claimed.

The SQLite fixtures use disposable databases or existing isolated test-store helpers. They do not establish native Windows UI coverage. The production costing lock differs from the test-store legacy switching behavior, so a separate native check remains necessary. No analyzer, test runner, build, app, or Actions was deliberately launched during authoring.
