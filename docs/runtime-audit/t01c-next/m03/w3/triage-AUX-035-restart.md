# M03-W3 proposed triage — `AUX-035.restart`

- **Central source:** `78c54d9de4556c1e0d3ec93216329c5f79d5f00e`, central `requirements.csv` / `gap-triage.csv`, lane M03-W3.
- **Prior/current disposition:** `MISSING / UNRESOLVED` (`NO_WORKER_CLAIM`); execution `NOT_RUN`.
- **Proposed disposition:** `MISSING / ENVIRONMENT`; no restart witness is claimed.
- **Indexed route/source:** `02b8cef554d2caf26b485b6813e366963d97ee49`, `lib/features/security/login_gate_page_methods_02.dart:276-347`; the web service reads a release catalog and triggers an ephemeral browser download (`lib/core/services/windows_release_catalog_web.dart:56-122`). The source path has no durable application state or local artifact registry to reopen.
- **Existing candidate:** `test/runtime_audit_t01c_m03_w3_windows_release_native_boundary_test.dart:5-18`, SHA-256 `d09ec33aeebed3b5a9cfb87c251f5b35e8e0e597ce57f46b87fc71ec8ae1fb39`, covers only the no-op native stub.
- **Rationale / next step:** The restart axis is not applicable to durable local application state in the inspected implementation; its relevant observable is browser-managed downloaded output. Confirm owner’s expected persistence boundary and use a fresh browser context plus artifact readback if a restart guarantee is intended. The isolated browser context/artifact observer is the missing environment capability. Keep missing/open pending that evidence or an applicability decision.
