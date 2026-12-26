# M03-W1 production round 20

- Candidate key: `AUX-069.restart` (latest ledger: MISSING, `tracking_lane=M03-W1`).
- Behavioral declaration: `test/runtime_audit_t01c_m03_w1_direct_pairing_provisional_rollback_test.dart:19` (extended to use a file-backed fixture and reopen it after rollback).
- Selector: run the existing Direct provisional claim and post-claim snapshot failure scenario, verify the in-process and serialized identity/settings preimages, close the store, reopen the same SQLite file in a fresh fixture, and independently verify the same identity and prior Direct settings remain.
- Scope/limitation: the restart witness follows the failed post-claim rollback path; it does not assert a successful Direct pairing survives restart. This adds a distinct durable-reopen axis to the existing failure witness and does not touch the accepted reversal claim. Static review only; execution remains `NOT_RUN`.
- Model setting: requested `gpt-6-luna / high`; actual runtime model/effort were not introspectable and are unverified.
- No application code changed. No tests, analyzer, build, app, or actions were run.
