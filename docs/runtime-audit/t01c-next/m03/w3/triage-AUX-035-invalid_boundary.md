# M03-W3 proposed triage — `AUX-035.invalid_boundary`

- **Central source:** `78c54d9de4556c1e0d3ec93216329c5f79d5f00e`, central `requirements.csv` / `gap-triage.csv`, lane M03-W3.
- **Prior/current disposition:** `MISSING / UNRESOLVED` (`NO_WORKER_CLAIM`); execution `NOT_RUN`.
- **Proposed disposition:** `MISSING / ENVIRONMENT`; no invalid-input witness is claimed.
- **Indexed route/source:** `02b8cef554d2caf26b485b6813e366963d97ee49`, `lib/features/security/login_gate_page_methods_02.dart:276-347` invokes the browser-only catalog flow. Web parsing at `lib/core/services/windows_release_catalog_web.dart:27-53,57-114` filters malformed names/URLs, parses optional fields, and falls back from the index to latest metadata.
- **Existing candidate:** `test/runtime_audit_t01c_m03_w3_windows_release_native_boundary_test.dart:5-18`, selector `M03 native Windows release catalog exposes no installer artifact`, SHA-256 `d09ec33aeebed3b5a9cfb87c251f5b35e8e0e597ce57f46b87fc71ec8ae1fb39` at `66ad262bc25c3d8ca1dfe8f9f6cccaefcedff19e`. It does not exercise web JSON invalid cases or the UI feedback path.
- **Rationale / next step:** Cover invalid index JSON, malformed release records, and failed index/latest responses with a controlled web test fixture; assert the exact empty/fallback result and visible dialog outcome. No web test runtime was available/used in this batch. If the route needs production injection to control the response, flag that seam for separate authorization. Keep missing/open.
