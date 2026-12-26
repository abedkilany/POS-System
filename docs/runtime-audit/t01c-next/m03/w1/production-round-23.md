# M03-W1 production round 23

- Candidate key: `AUX-069.cross_module` (latest ledger: MISSING, `tracking_lane=M03-W1`).
- Existing behavioral declaration: `test/runtime_audit_t01c_m03_w1_direct_setup_success_flow_test.dart:17`.
- Selector: drive Sync Setup's Direct pairing flow through the control-plane claim and initial snapshot relay; verify the receiving runtime identity and persisted `DirectSyncSettings` reflect the claimed Host device, Direct transport, and completed setup.
- Scope/limitation: the witness establishes the UI/control-plane-to-local-runtime/settings consumer handoff but uses a snapshot generated from the same fixture rather than a separate Host store with distinct business rows. Existing declaration retained; no duplicate test was added. Static review only; execution remains `NOT_RUN`.
- Model setting: requested `gpt-6-luna / high`; actual runtime model/effort were not introspectable and are unverified.
- No application code changed. No tests, analyzer, build, app, or actions were run.
