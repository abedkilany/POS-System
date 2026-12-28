# R12 A06 progress register

Base: `b5c50cf11066e93183f8785e5acc64b9dfb48516`  
Architect branch: `audit/t01c/next/r12-a06`  
Workers use separate `audit/t01c/next/r12-a06-w1` through `-w3` branches. Candidate evidence remains `NOT_RUN`; no central ledger or projection is edited here.

| Worker | Task | Result | Candidate branch commit |
|---|---|---|---|
| W1 | R12-F1-01 AUX-002.cross_module, AUX-002.retry_idempotency | Accepted: matching downloaded update artifact reused on same-release retry; Settings/SQLite and request-count witness added. | `1ff518bb3ba8b23c9d1525358d25a9a745d40bf8` |
| W2 | R12-F2-01 BAR-002.physical_reads_writes, BAR-002.restart | Blocked at route/ownership boundary: task points to barcode scanner; print settings live in A02-W2-owned labels page. Existing witness verifies saved dialog options after AppStore reinitialization only. | none |
| W2 | R12-F2-05 INV-025.retry_idempotency | Accepted: per-warehouse in-flight print guard; overlapped dispatch is suppressed while a later explicit reprint remains possible. | `49c7d76` |
| W3 | R12-F3-01 AUX-045.permissions | Accepted: empty-grant actor can clear ephemeral draft; SQLite witness confirms no conversation/turn writes. No production change. | `75496aa` |
| W3 | R12-F3-02 AUX-047.retry_idempotency | Accepted: unchanged normalized title returns before store write; repeat-rename UI/SQLite witness added. | `f4e44b2` |

All accepted worker commits above were pushed to their worker branches. Tests, Analyzer, Build, app, and Actions were not run. No PR was opened and no branch was merged.

## Active queue

- W1: R12-F1-02 (AUX-032 normal, invalid boundary, permissions); permission policy remains unresolved in prior R4 evidence, so no policy is inferred.
- W2: R12-F2-04 cross-owner review (DLV-004, A02-W3 owns the file), then independent owned work if blocked.
- W3: R12-F3-03 (AUX-050.permissions).
