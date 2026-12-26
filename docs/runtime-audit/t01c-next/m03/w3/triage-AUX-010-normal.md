# M03-W3 proposed triage — `AUX-010.normal`

- **Central source:** `78c54d9de4556c1e0d3ec93216329c5f79d5f00e`, central `requirements.csv` / `gap-triage.csv`, lane M03-W3.
- **Prior/current:** `PARTIAL / UNRESOLVED` (`HISTORICAL_PAIR_WITHOUT_INDEPENDENT_SIGNOFF`); execution `NOT_RUN`.
- **Proposed:** `PARTIAL / TEST_ONLY`; no acceptance or test-run claim.
- **Source:** `02b8cef554d2caf26b485b6813e366963d97ee49`, actual app initialization in `lib/app_split_01.dart:96-123` calls `_store.runtime.initialize(hydrateHeavyData: false)`. Fixture initialization is in `test/runtime_audit_t01c_m03_fixture.dart:64-100`, including a fresh `AppStore`, `store.runtime.initialize()`, and heavy-data hydration.
- **Existing witness:** lane head `66ad262bc25c3d8ca1dfe8f9f6cccaefcedff19e`, `test/runtime_audit_t01c_m03_w3_startup_hydration_restart_test.dart:13-76`, selector `M03 fresh AppStore startup hydrates a persisted product after SQLite reopen`, full-file SHA-256 `933a341fc7158ea1aab310bb5b3c94bec5c815b774b029d5f0823d3668e19824`.
- **Rationale:** The witness initializes an AppStore from the actual fixture, persists a product with fixed ID/name/code, then starts a fresh store on the same file and confirms the product is hydrated. It supports the store initialization success path; the app-level `VentioApp` error/ready widget transition is not driven. Retain PARTIAL and open.
