# M03-W1 production round 19

- Candidate key: `AUX-069.physical_reads_writes` (latest ledger: MISSING, `tracking_lane=M03-W1`).
- Existing behavioral declaration: `test/runtime_audit_t01c_m03_w1_direct_pairing_provisional_rollback_test.dart:19`.
- Selector: drive the real Sync Setup pairing flow through a successful provisional claim and then a failed post-claim snapshot rebuild. The witness captures the application identity plus serialized identity and Direct settings from `LocalDatabaseService` before the operation, then independently reads them after failure and checks the persisted preimage and prior settings remain.
- Scope/limitation: this supplies an independent persisted-state readback for the rollback path, but is a failure-only witness and does not map every table or successful pairing write in the operation. Existing declaration retained; no duplicate test was added. Static review only; execution remains `NOT_RUN`.
- Model setting: requested `gpt-6-luna / high`; actual runtime model/effort were not introspectable and are unverified.
- No application code changed. No tests, analyzer, build, app, or actions were run.
