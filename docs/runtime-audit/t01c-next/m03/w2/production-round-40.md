# M03-W2 production round 40 — correct reset-grant witness

- Requested worker model/reasoning: `gpt-6-luna / high`; runtime introspection unverified.
- Pinned central ledger: `78c54d9de4556c1e0d3ec93216329c5f79d5f00e`.
- Exact key: `AUX-023.failure_atomicity`, current `PARTIAL / UNRESOLVED`; retain `PARTIAL`, proposed category `IMPLEMENTATION_DEFECT` for owner review.
- Execution: `NOT_RUN`. No production files or central ledger changed.

## Evidence correction to round 39

Round 39's test outcome description overstated the witness. At test revision `85682f9ca186b67542136098f64ee868e3b536fb`, `test/runtime_audit_control_plane_reset_grant_atomicity_test.mjs:45-50` explicitly sets `priorGrantActive = false` when the handler issues its update, then throws on the next insert. Its assertion at lines 77-79 expects `priorGrantActive === true`. Static inspection therefore shows the test's modeled state and expected state disagree; it does not establish a passing witness for failure atomicity. Full-file SHA-256 remains `e9dc6ed93bcd1d04197d02f9bb2bab6c4eaf7e8e987946e56bb6bd7fee08ca9f`.

The implementation concern remains independently source-backed: at `02b8cef554d2caf26b485b6813e366963d97ee49:server_api/admin/password-reset.js:88-106`, the route invalidates active grants at line 90, inserts the replacement at lines 91-94, and catches insertion errors at lines 105-106 without a transaction. This supports a suspected defect, not a verified behavior result. Keep this key open and do not cite the current test as a valid failure-atomicity witness until its fixture and assertions are repaired and independently reviewed.

## Updated disposition

| Requirement | Old status/category | Proposed status/category | Rationale |
| --- | --- | --- | --- |
| `AUX-023.failure_atomicity` | `PARTIAL / UNRESOLVED` | `PARTIAL / IMPLEMENTATION_DEFECT` | Sequential update/insert route has a source-visible non-atomic failure window; current test stub contradicts its own expected state, so no closure is proposed. |

No test, analyzer, build, app, or Actions workflow was run. The issue remains open pending owner review and a corrected, independently valid witness or implementation repair in an authorized phase.
