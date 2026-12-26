# M03-W1 production round 22

- Candidate key: `AUX-069.invalid_boundary` (latest ledger: MISSING, `tracking_lane=M03-W1`).
- Behavioral declaration: `test/runtime_audit_t01c_m03_w1_direct_setup_claim_failure_boundary_test.dart`.
- Selector: drive the actual Sync Setup Direct claim with an invalid one-time code response (HTTP 400) before any successful provisional claim; assert the snapshot relay is never opened and both in-memory and persisted identity/Direct settings remain exactly at their pre-attempt values.
- Scope/limitation: this is the pre-claim invalid boundary and asserts no provisional state was created; it does not cover exceptions after a successful claim, which are handled by the separate rollback witness. Static review only; execution remains `NOT_RUN`.
- Model setting: requested `gpt-6-luna / high`; actual runtime model/effort were not introspectable and are unverified.
- No application code changed. No tests, analyzer, build, app, or actions were run.
