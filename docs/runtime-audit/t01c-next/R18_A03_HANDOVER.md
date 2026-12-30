# R18-A03 handover

Base: `4efb5d6db6d6b91571378a6703e3dc9b7edb3f9e`  
Branch: `audit/t01c/r18/a03`  
Scope: 35 open requirement-axis entries routed in R17 batch 26.  
Execution: `NOT_RUN` for every key. No tests, Analyzer, Build, app, or Actions were run.

## Worker lanes and result

### W1 — lifecycle cleanup and replay

Owned `AUX-004.*`, `AUX-073.reversal`, and `SYS-036.retry_idempotency` (6 axes).

- `AUX-004`: eligible expired tombstones are deleted from their typed SQLite tables in the same Drift transaction that persists sync metadata. On failure, SQLite rolls back and the AppStore restores the in-memory preimage. Updated source-only witnesses cover physical rows, injected late failure, reopen, and refresh; all remain `NOT_RUN`.
- `AUX-073.reversal`: remains open. Startup duplicate-cost normalization has no attributable preimage archive, inverse, or verified restore caller under the documented recovery policy.
- `SYS-036.retry_idempotency`: remains open. Generic SQL scripts have no stable intent ID or durable receipt; identical SQL can also be an intentional second operation.

Details: [A03_R18_PROGRESS.md](A03_R18_PROGRESS.md).

### W2 — identity, transfer, and sync contracts

Owned `SEC-001.*`, `SYS-018.*`, `SYS-019.*`, `SYS-020.failure_atomicity`, `SYS-022.retry_idempotency`, `SYS-023.sync`, `SYS-024.*`, `SYS-025.*`, `SYS-026.failure_atomicity`, and `SYS-044.*` (16 axes).

- `SEC-001`: existing local bootstrap already stores its stable request receipt with identity, role/user, and defaults in a local transaction. No remote registration or live route claim is made.
- `SYS-018/019/020`: local transfer request, approval, and activation now stage their business state and sync outbox rows in a SQLite transaction. Transfer/approval accept a stable request ID and durable local receipt; activation publishes the runtime Host identity only after commit. Source evidence was updated and remains `NOT_RUN`.
- `SYS-022/023/024/025/026/044`: remain open where evidence needs a supported remote route, receiver/readback, stable Host/Client command receipt, or owner-defined partial-failure/recovery semantics. Local transactions do not establish remote replay or distributed atomicity.

Details: [A03_SEC_SYS_PROGRESS.md](r18/A03_SEC_SYS_PROGRESS.md).

### W3 — maintenance, inventory, reporting, monitoring

Owned `AUX-015.sync`, `AUX-075.*`, `AUX-076.*`, `INV-008.retry_idempotency`, `INV-009.retry_idempotency`, and `RPT-017.invalid_boundary` (13 axes).

- `AUX-076.permissions`: both monitoring implementations now require `syncManage` before remote legacy-link repair or local Host Registry adoption. A source-contract regression witness was authored and remains `NOT_RUN`.
- `AUX-075.*`: remains open pending an authoritative receiver, remote readback, supported route, stable replay receipt, and post-failure adoption contract.
- `AUX-015.sync`: remains open; the local repair transaction records outbox changes afterward, and the manufacturing receiver handover is outside this lane.
- `INV-008/009.retry_idempotency`: remain open pending owner semantics for repeated inventory actions and stable same-intent identity.
- `RPT-017.invalid_boundary`: remains open. The Reports page has no user-selected date interval and the candidate locator was not accepted as evidence.

Details: [R18_A03_W3_PROGRESS.md](R18_A03_W3_PROGRESS.md).

## Review and shared routing

The three lane reports were reviewed together against `R17_OPEN_ROUTING_BATCH26.csv` and `r17/R17_CENTRAL_TRIAGE_BATCH26.csv`. Those R17 source files remain unchanged. The report above distinguishes local source changes from unresolved policy, route, remote receipt, and recovery boundaries; no key is marked accepted and every execution field remains `NOT_RUN` pending central review.

## Delivery limits

This handover does not establish runtime behavior, remote service delivery, or cross-process execution. Legacy/web multi-key persistence has no shared transaction API; remote ACK, recovery, and replay receipt contracts remain external dependencies for the keys listed above. No merge to `main` was made.
