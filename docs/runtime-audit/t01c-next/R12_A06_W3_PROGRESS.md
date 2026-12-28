# R12 A06 W3 progress

All execution remains `NOT_RUN`. No test, analyzer, build, app, or Actions was run.

| Task | Status | Commit / witness | Review note |
|---|---|---|---|
| R12-F3-01 AUX-045.permissions | Candidate accepted | `75496aa`; `test/runtime_audit_r12_a06_w3_aux045_permissions_test.dart`, SHA-256 `3f143b32989fc1286e008da41e3e5d1c1cd1981976c3f286a8aea4be1ed74b7c` | Empty-grant actor clears only the local draft; independent SQLite read observes zero conversation/turn rows. Existing behavior required no source change. |
| R12-F3-02 AUX-047.retry_idempotency | Candidate accepted | `f4e44b2`; `test/runtime_audit_r12_a06_w3_aux047_retry_idempotency_test.dart`, SHA-256 `48ff58daff11ae7593f03d50cd92610343d3c4871978ad5d124b3d2a4266721d` | Same displayed title returns before store write; UI witness compares `updated_at` after a delayed replay. |
| R12-F3-03 AUX-050.permissions | Candidate accepted | `730790c`; `test/runtime_audit_r12_a06_w3_aux050_permissions_test.dart`, SHA-256 `f44bf3fc5166e316633418dfe3fd9e1e25b1f3835bb2faa140212bfc8f7da415` | Excel export requires `reports.export` and current source-tool access; restricted actor sees no Excel control and does not reach the picker. |
| R12-F3-04 AUX-051.calculation / cross_module | Blocked | No candidate | Existing package is a PDF writer; `PdfDocumentParserBase` is abstract, and no independent PDF text reader is in project dependencies. Proving exported values would require an unowned custom Flate/ToUnicode parser. |
| R12-F3-05 CSH-011.calculation | Blocked | No candidate | Assigned `cash_history_panel.dart` has no shift-report path. Actual button is in unowned `cash_page_methods_04.dart`; builder is in unowned `core/services/cash_shift_report_pdf_service.dart`. Existing accepted witnesses cover dispatch, not calculated amounts; no PDF text reader is available for a numeric output assertion. |
