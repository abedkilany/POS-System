# M03 continuation 89 — grouped W3 closure proposals

Status: OPEN / active. W3 continues; W1 and W2 stopped. All execution remains `NOT_RUN`.

## Newly manager-supported central proposals

W3 Round 29 supplies one shared Settings-entry witness for four exact axes. The manager independently reviewed the current rows, source routes, selectors, fixture, full-file SHA-256, and independently derived assertions, and supports `ACCEPTED_NOT_RUN / TEST_ONLY` for:

- `AUX-031.normal` — valid manifest results in a rendered Install Update action.
- `AUX-031.invalid_boundary` — incomplete Windows manifest yields no latest update/path and leaves Check for updates available.
- `AUX-078.normal` — cached-account refresh and no-token local Host fallback both reach the positive Direct capability path.
- `AUX-078.physical_reads_writes` — independent SQLite/secure-store readback for session refresh plus no-account-cache SQLite pre/post comparison for fallback.

The shared test is `test/runtime_audit_t01c_m03_w3_settings_update_and_entitlement_entry_test.dart` at `8d5afb224fd4feabbe0443719a9781759c7746fd`, full-file SHA-256 `c228ca432e7bfffc36ae1aa8a75167a2c07a25cc47cfd6f5fdb09b3c40f251e1`. The manager record is `decision-AUX-031-078-settings-entry.md`. Update checks are Windows-gated; no download/install or denied/failed entitlement outcome is claimed. The test was not run. Central rows remain open pending independent consolidation.

## Current scope and refs

Canonical ledger: `78c54d9de4556c1e0d3ec93216329c5f79d5f00e`. Central M03 remains 636 total, 452 accepted, 184 open (129 PARTIAL, 45 MISSING, 10 BLOCKED); open category totals remain 116 UNRESOLVED, 19 TEST_ONLY, 38 IMPLEMENTATION_DEFECT, 5 FUNCTIONAL_DECISION, 6 ENVIRONMENT.

Heads read from GitHub after the batch:

- Manager: `c9aab5f6a2f9c12769e5101226f1a8785fff4494`
- W1 stopped: `8ce9eec206710712ef905081914fae73e795a2f0`
- W2 stopped: `5f354fab00ae0865664ef7992747494ecfcec0ba`
- W3 active: `1be605ccaa0a59dad5addab12b2df342ee2d0c61`

Seven manager-supported worker proposals are now pending central review: W2 `AUX-033.invalid_boundary`, W2 `SYS-017.invalid_boundary`, W1 `AUX-069.retry_idempotency`, and the four W3 Settings-entry keys above. None is counted as accepted in the central ledger.

W3 is proceeding to closeable UNRESOLVED rows. Requested worker model/effort was `gpt-6-luna / high`; runtime introspection is unverified. No production source or central ledger changed; no tests, analyzer, build, app, Actions, merge, or phase change occurred.
