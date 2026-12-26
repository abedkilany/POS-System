# M03-W1 production round 30

- Candidate key: `SYS-005.reversal` (latest ledger: MISSING, `tracking_lane=M03-W1`).
- Existing behavioral declaration: `test/runtime_audit_t01c_m03_w1_direct_recovery_identity_failure_atomicity_test.dart:14`.
- Exact partial evidence: the recovery claim reaches `/api/sync/recovery/claim` and returns a recovered identity; a SQLite trigger then aborts the `app_identity_v1` write. The service returns failure, but the in-memory identity has the recovered Store/device values while the serialized SQLite identity remains the prior value. This documents an un-compensated partial recovery state.
- Limitation: the witness demonstrates divergence/failure, not compensating values or preservation of attributable history; it cannot close the reversal requirement. Keep `SYS-005.reversal` PARTIAL/open if this candidate is accepted. Existing declaration retained; no duplicate test was added. Static review only; execution remains `NOT_RUN`.
- Model setting: requested `gpt-6-luna / high`; actual runtime model/effort were not introspectable and are unverified.
- No application code changed. No tests, analyzer, build, app, or actions were run.
