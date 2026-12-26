# M03-W1 production round 04

- Requested model assignment: `gpt-6-luna` / `high`; actual worker runtime is unverified.
- Current ledger reviewed at architect checkpoint `2aba53d81e5f6e125de403307bac502667b693c8`; scope is `tracking_lane=M03-W1`.
- Candidate: `AUX-021.cross_module` (MISSING).
- Test selector: `admin subscriber edit reaches the account login consumer` in `test/runtime_audit_t01c_m03_w1_admin_subscriber_cross_module_test.dart`.
- The test drives the admin UI PATCH for one account, records the receiving state, then calls the account login consumer and checks the returned Direct entitlement flag. It checks the subscriber/account identity across the admin write and consumer read.
- This is a behavioral candidate only and remains `NOT_RUN`. No test, analyzer, build, app, or Actions were run. It is not an acceptance decision.
