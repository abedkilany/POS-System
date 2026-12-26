# M03-W2 production round 12

The current architect ledger reassigns `AUX-022.restart` to M03-W2. At selection, it is `MISSING`, with no accepted witness, worker claim, or existing candidate in the ledger. Other `AUX-022` axes are out of scope for this batch.

Candidate declaration: `test/runtime_audit_t01c_m03_w2_admin_subscriber_delete_restart_test.dart` — `M03 confirmed subscriber deletion remains absent after page remount`. The test drives the admin page through an initial GET, confirmed DELETE, and a fresh page mount that performs another GET against the same persistent mock server state. It asserts the deleted subscriber is absent after the remount, with one DELETE and three list requests. This addresses the delete operation's reopen/remount boundary without repeating cancel, concurrency, or cross-module witnesses.

Limitation: the test models persistence at the server boundary and remounts the page in the same test process. It does not stop and relaunch the application or exercise a real service restart. Keep the candidate scoped to observable remount/reopen behavior unless the architect requires a process-restart witness. Execution remains `NOT_RUN`.

Required model setting: `gpt-6-luna` / `high`. Actual worker runtime model and reasoning effort: unverified; runtime introspection is unavailable in this session.

No application code changed. No test, analyzer, build, app, or action was run.
