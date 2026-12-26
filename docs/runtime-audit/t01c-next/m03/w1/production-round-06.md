# M03-W1 production round 06

- Requested model assignment: `gpt-6-luna` / `high`; actual worker runtime is unverified.
- `AUX-076.sync` is marked supplemental/duplicate with no status change per architect review. Its queue readback overlaps accepted registry adoption and persistence evidence and does not establish a required sync event or another consumer.
- Current ledger reviewed at architect checkpoint `2aba53d81e5f6e125de403307bac502667b693c8`; scope is `tracking_lane=M03-W1`.
- Candidate: `SYS-007.failure_atomicity` (MISSING).
- Test selector: `Settings business reset failure leaves durable product preimage and cleared runtime state` in `test/runtime_audit_t01c_m03_w1_settings_business_reset_failure_atomicity_test.dart`.
- The test drives the Settings Backups reset flow through its confirmation, protection, and owner-password steps; an SQLite trigger aborts the `products_v4` write. It then independently reads durable products, identity, and sync queue and compares those with application state.
- Candidate remains `NOT_RUN` and requires architect review. No test, analyzer, build, app, or Actions were run.
