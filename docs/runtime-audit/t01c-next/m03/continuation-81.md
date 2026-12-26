# M03 continuation 81 — subscriber read failure

- Accepted `AUX-009.failure_atomicity` using `test/runtime_audit_t01c_m03_w1_admin_subscriber_list_failure_route_test.dart`, selector `M03 admin subscriber page shows a failed list read without local writes`. It drives the actual AdminSubscribersPage GET, injects a 503, verifies the visible error and exact local SQLite preimage. This covers the GET failure boundary and makes no remote mutation claim.
- Re-anchored `AUX-001.normal`, `AUX-017.normal`, and `AUX-039.invalid_boundary` to the current real page/export test sources documented in continuations 79 and 80. Also re-anchored `AUX-013.permissions` to dual recovery-checkpoint permission denial and `SYS-035.permissions` to the actual read-only SQL editor. These already-counted pairs do not add to pair totals.
- Tests were reviewed statically only; all remain `NOT_RUN`. No tests, analyzer, build, app, or Actions ran. No application code changed.
- Global: 3,428 mandatory pairs; 2,356 accepted, 737 PARTIAL, 292 MISSING, 43 BLOCKED; 1,072 open; accepted share 68.7281%. M03: 616 accepted, 96 PARTIAL, 45 MISSING, 6 BLOCKED; 147 open.
- Requested worker model/reasoning were `gpt-6-luna / high`; actual worker runtime configuration remains unverified.
