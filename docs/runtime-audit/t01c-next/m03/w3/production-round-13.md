# M03-W3 T01c Production Round 13

- Selected `AUX-031.restart` from the refreshed M03-W3 ledger. The check-for-updates route reads the release manifest and restores a matching cached installer path from the local SQLite store.
- Candidate selector: `test/runtime_audit_t01c_m03_w3_update_check_restart_test.dart` — `M03 update check after store reopen restores the matching installer record`.
- The test seeds an exact installer record and artifact, closes/reopens the SQLite-backed fixture, supplies the release manifest through an injected `MockClient`, then checks the returned update, restored path, and artifact bytes. It is limited to Windows because `AppUpdateService.checkForUpdate` is supported there.
- Requested/assigned worker configuration: `gpt-6-luna` / `high`. Runtime configuration is not introspectable and remains unverified.
- No application code changed. Static review only; tests, analyzer, build, app, and Actions were not run. Execution remains `NOT_RUN`.
