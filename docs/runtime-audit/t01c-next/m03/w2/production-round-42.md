# M03-W2 production round 42 — align reset-grant failure witness

- Requested worker model/reasoning: `gpt-6-luna / high`; runtime introspection unverified.
- Pinned central ledger: `78c54d9de4556c1e0d3ec93216329c5f79d5f00e`.
- Exact key: `AUX-023.failure_atomicity`, current `PARTIAL / UNRESOLVED`; proposed `PARTIAL / IMPLEMENTATION_DEFECT`, pending owner/central review. Execution remains `NOT_RUN`.

## Test-only witness correction

- Source revision/path/lines: `02b8cef554d2caf26b485b6813e366963d97ee49:server_api/admin/password-reset.js:88-106`. The route awaits an `UPDATE` that invalidates active reset grants at line 90, then awaits the replacement `INSERT` at lines 91-94; insertion failure is caught and returned as an error at lines 105-106.
- Test revision/path/selector: `6373cc2d290bdae944c817ca36f8ecae0b67c86d:test/runtime_audit_control_plane_reset_grant_atomicity_test.mjs:24-83`, `failed reset-grant insertion follows prior grant invalidation (R66)`.
- Full-file SHA-256: `d63512cf8e055f807bc9a563e366f10d166f79294d709827869838d0139c8630`.
- Fixture: signed test admin request invokes the actual handler; the test replaces `pg.Pool.prototype.query`, which is the `Pool` class used in `server_api/_db.js`, and models one previously active grant. The stub marks it inactive when it receives the route's `UPDATE` and throws when it receives the later `INSERT`.
- Independently derived assertions: handler response is HTTP 500 and the stub's prior-grant state is inactive after the modeled update followed by failed insert (test lines 77-79). The title and assertion now match the source control flow and fixture side effects. This is a source/control-flow witness using a query stub, not a real PostgreSQL transaction or independent durable readback.

## Disposition

| Requirement | Old status/category | Proposed status/category | Rationale |
| --- | --- | --- | --- |
| `AUX-023.failure_atomicity` | `PARTIAL / UNRESOLVED` | `PARTIAL / IMPLEMENTATION_DEFECT` | The source and aligned stub witness expose invalidation before failed replacement insertion. Keep PARTIAL because this test does not independently inspect durable receiver state and does not establish owner-approved recovery semantics. |

Execution remains `NOT_RUN`. This correction supersedes round 39's claim that the prior grant remained active and round 40's description of the contradictory test assertion. No production source or central ledger changed.
