# M03-W3 T01c Production Round 16

- Selected `AUX-009.sync` from the current M03-W3 ledger. The operation is refreshing the platform-admin subscriber list from the control-plane receiver.
- Candidate selector: `test/runtime_audit_t01c_m03_w3_admin_subscribers_sync_test.dart` — `M03 subscriber refresh syncs the latest receiver row into the admin page`.
- The test loads one subscriber through a mocked GET endpoint, changes the receiver fixture, invokes the actual Refresh button, and checks that the UI replaces the old row with the new response. It also verifies both requests use the persisted admin bearer token.
- Requested/assigned worker configuration: `gpt-6-luna` / `high`. Runtime configuration is not introspectable and remains unverified.
- No application code changed. Static review only; tests, analyzer, build, app, and Actions were not run. Execution remains `NOT_RUN`.
