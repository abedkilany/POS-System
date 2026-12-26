# M03-W1 production round 02

- Requested model assignment: `gpt-6-luna` / `high`; actual worker runtime is unverified.
- Current ledger reviewed: architect checkpoint `2aba53d81e5f6e125de403307bac502667b693c8`.
- Candidate: `AUX-069.reversal` (`M03-W1`, owner `W19`).
- Test selector: `failed post-claim Direct snapshot restores provisional identity and settings` in `test/runtime_audit_t01c_m03_w1_direct_pairing_provisional_rollback_test.dart`.
- Added independent reads of persisted `app_identity_v1` and `DirectSyncSettings.storageKey` before and after a successful provisional claim followed by a later snapshot-manifest failure. The existing candidate already checks the in-memory identity and decoded settings preimage.
- Scope limit: static source and test review only. The test remains `NOT_RUN`; no test, analyzer, build, app, or Actions were run. This is a worker candidate, not an acceptance decision.
