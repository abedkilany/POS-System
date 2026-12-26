# M03-W1 production round 24

- Candidate key: `AUX-069.concurrency` (latest ledger: MISSING, `tracking_lane=M03-W1`).
- Behavioral declaration: `test/runtime_audit_t01c_m03_w1_direct_setup_claim_concurrency_test.dart`.
- Selector: hold the first Direct Setup claim response, tap Connect again while the claim is pending, assert the busy UI disables the action and the control plane receives exactly one claim, then release an HTTP 400 and verify no snapshot relay or identity/settings mutation occurred.
- Scope/limitation: this covers UI-level concurrent claim exclusion before a provisional claim succeeds; it does not cover overlap during post-claim snapshot import or server-side claim serialization. Static review only; execution remains `NOT_RUN`.
- Model setting: requested `gpt-6-luna / high`; actual runtime model/effort were not introspectable and are unverified.
- No application code changed. No tests, analyzer, build, app, or actions were run.
