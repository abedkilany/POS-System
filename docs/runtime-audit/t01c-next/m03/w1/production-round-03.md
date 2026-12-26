# M03-W1 production round 03

- Requested model assignment: `gpt-6-luna` / `high`; actual worker runtime is unverified.
- Current ledger reviewed at architect checkpoint `2aba53d81e5f6e125de403307bac502667b693c8`.
- Candidate for independent status review: `SYS-005.reversal` (`M03-W1`).
- Existing behavioral declaration: `failed recovery identity write leaves memory and SQLite divergent` in `test/runtime_audit_t01c_m03_w1_direct_recovery_identity_failure_atomicity_test.dart`.
- The unrun test injects an SQLite abort after Direct recovery claim, then checks the durable identity remains at its preimage while the runtime identity contains the recovered store/device values. It demonstrates that the observed path does not restore the in-memory preimage after the failed durable write.
- This is a negative boundary candidate only. It cannot close reversal; if independently accepted, it can support a scoped `PARTIAL` disposition. Execution remains `NOT_RUN`; no test, analyzer, build, app, or Actions were run.
