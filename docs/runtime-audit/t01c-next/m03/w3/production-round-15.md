# M03-W3 T01c Production Round 15

- Selected `AUX-009.restart` from the current M03-W3 ledger. This is the platform-admin subscriber-management route.
- Candidate selector: `test/runtime_audit_t01c_m03_w3_admin_subscribers_restart_test.dart` — `M03 subscriber management resumes from the durable admin cache after reopen`.
- The test saves an admin cache into the file-backed local store and secure-storage fixture, closes/reopens the fixture, independently reads the raw SQLite cache row, then opens `AdminSubscribersPage` with a mocked subscriber endpoint. It checks the resumed admin bearer token and loaded subscriber row.
- Requested/assigned worker configuration: `gpt-6-luna` / `high`. Runtime configuration is not introspectable and remains unverified.
- No application code changed. Static review only; tests, analyzer, build, app, and Actions were not run. Execution remains `NOT_RUN`.
