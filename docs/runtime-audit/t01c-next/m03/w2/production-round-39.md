# M03-W2 production round 39 — reset-grant failure hypothesis

- Requested worker model/reasoning: `gpt-6-luna / high`; runtime introspection unverified.
- Current central row: `AUX-023.failure_atomicity`, M03-W2, `PARTIAL / UNRESOLVED` (`HISTORICAL_PAIR_WITHOUT_INDEPENDENT_SIGNOFF`), pinned at `78c54d9de4556c1e0d3ec93216329c5f79d5f00e`.
- Proposed worker disposition: retain `PARTIAL`; reclassify the provisional category to `IMPLEMENTATION_DEFECT` for architect review. The static source/test evidence identifies a suspected split but no runtime result or central acceptance.

## Source-backed concern

- Owner route: `02b8cef554d2caf26b485b6813e366963d97ee49:server_api/admin/password-reset.js:88-106`.
- The handler first updates active `password_reset_grants` to `used_at=now()` (line 90), then separately inserts the replacement grant (lines 91-94), and only returns success after the insert (95-104). There is no transaction around invalidation and insertion in this route. If insertion fails, the existing grant can be invalidated while the request returns an error. This is a static defect hypothesis, not a runtime observation.
- Minimal proposed fix for a later authorized implementation phase: perform replacement grant insertion and prior-grant invalidation atomically, preserving the previous active grant if the new grant cannot be committed. Do not change production code in T01c.

## Focused future witness already present

- Test revision/path/selector: `85682f9ca186b67542136098f64ee868e3b536fb:test/runtime_audit_control_plane_reset_grant_atomicity_test.mjs:24-83`, `failed reset-grant insertion leaves the prior grant active (R66)`.
- Full-file SHA-256: `e9dc6ed93bcd1d04197d02f9bb2bab6c4eaf7e8e987946e56bb6bd7fee08ca9f`.
- Fixture: calls the real `server_api/admin/password-reset.js` handler with a signed test admin token and a controlled `pg.Pool.prototype.query` stub. The stub starts with one prior grant active, makes the route’s update mark it inactive, and throws on the subsequent insert.
- Independently derived expected outcome/assertions: the failed handler returns HTTP 500 and the prior valid grant remains active; the test asserts both at lines 77-79. The handler’s sequential source order contradicts the stubbed invariant under the current code. The stub models query side effects in memory rather than reading a real disposable PostgreSQL database, so this is a focused candidate/static defect indicator only, not a durable receiver witness or executed failure result.
- Execution remains `NOT_RUN`; the test was not run. Keep the requirement open pending independent review and an owner-approved recovery invariant.

No production source changed. No central ledger row was modified.
