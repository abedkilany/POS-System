# M03-W3 proposed triage — `AUX-010.restart`

- **Central source:** `78c54d9de4556c1e0d3ec93216329c5f79d5f00e`, central `requirements.csv` / `gap-triage.csv`, lane M03-W3.
- **Prior/current:** `PARTIAL / UNRESOLVED` (`HISTORICAL_PAIR_WITHOUT_INDEPENDENT_SIGNOFF`); execution `NOT_RUN`.
- **Proposed:** `PARTIAL / TEST_ONLY`; no acceptance or test-run claim.
- **Source:** `02b8cef554d2caf26b485b6813e366963d97ee49`, startup entry `lib/app_split_01.dart:96-123`; fresh AppStore is created and initialized by `test/runtime_audit_t01c_m03_fixture.dart:64-100`.
- **Existing witness:** lane head `66ad262bc25c3d8ca1dfe8f9f6cccaefcedff19e`, `test/runtime_audit_t01c_m03_w3_startup_hydration_restart_test.dart:16-25,52-75`, selector `M03 fresh AppStore startup hydrates a persisted product after SQLite reopen`, SHA-256 `933a341fc7158ea1a1ab310bb5b3c94bec5c815b774b029d5f0823d3668e19824`.
- **Rationale:** A file-backed database is closed, reopened through a new fixture/AppStore, and independently queried; product ID/name/code remain available and the stored JSON bytes are unchanged. This proves one restart-persistence path for a product row. It does not verify all state hydrated during startup; retain PARTIAL/open.
