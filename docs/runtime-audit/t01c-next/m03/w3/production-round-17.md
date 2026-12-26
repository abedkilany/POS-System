# M03-W3 T01c Production Round 17

- Selected `AUX-009.cross_module` from the current M03-W3 ledger. The platform-admin subscriber edit crosses account, store, and subscription records, and the subsequent subscriber-list GET is the consumer readback.
- Candidate selector: `test/runtime_audit_t01c_m03_w3_admin_subscriber_cross_module_readback_test.mjs` — `subscriber PATCH persists account, store, and subscription values read by a later GET`.
- The test drives the real admin subscriber handler through PATCH and a separate GET. Its PostgreSQL query fixture keeps receiver state by table and returns the merged row to the GET consumer, which independently asserts every edited field.
- Requested/assigned worker configuration: `gpt-6-luna` / `high`. Runtime configuration is not introspectable and remains unverified.
- No application code changed. Static review only; tests, analyzer, build, app, and Actions were not run. Execution remains `NOT_RUN`.
