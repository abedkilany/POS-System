# M02-W2 continuation 166

**Prior head:** `b563557d3075c9a3dbe42a9006c5597cb1946e34`.

**Execution:** recorded final evidence locator and verified publication. No test, analyzer, build, application, runtime, or Actions execution. `SET-015.sync` remains PARTIAL / NOT_RUN, with no acceptance claim.

## Final test evidence locator

- Requirement: `SET-015.sync` (M02-W2)
- Test revision: `b563557d3075c9a3dbe42a9006c5597cb1946e34`
- Path: `test/runtime_audit_w15_device_policy_test.dart`
- Selector: `AUD-T01C-W15-008 negative-cash setting gates the real cash outflow policy hook`
- Lines: 212-260
- Full-file SHA-256: `d2c45588f8c983f1f59dbab08e7554af9f4fdc51a8ce24014b6e53c8b8282d10`
- Fixture: isolated phase-5 SQLite AppStore fixture from `support.readyPhase5SqliteStore()`; a cash drawer is seeded and the profile is explicitly updated to `allowNegativeCashBalance=false`.
- Independent expected outcome: durable profile and event payload both contain `false`; event envelope is `store_profile` / `store` / `update`; pending-row and queue cardinalities agree with the persisted event's `isSynced` state. The receiver/ACK path is not exercised.
- Execution: `NOT_RUN`.

The witness remains a local outbox candidate, not full transport evidence. `git diff --check` and JSON parsing passed before publication; no test ran.
