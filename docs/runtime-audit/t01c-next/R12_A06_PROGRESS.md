# R12 A06 progress register

Base: `b5c50cf11066e93183f8785e5acc64b9dfb48516`  
Architect branch: `audit/t01c/next/r12-a06`  
Workers use separate `audit/t01c/next/r12-a06-w1` through `-w3` branches. Candidate evidence remains `NOT_RUN`; no central ledger or projection is edited here.

| Worker | Task | Result | Candidate branch commit |
|---|---|---|---|
| W1 | R12-F1-01 AUX-002.cross_module, AUX-002.retry_idempotency | Accepted: matching downloaded update artifact reused on same-release retry; Settings/SQLite and request-count witness added. | `1ff518bb3ba8b23c9d1525358d25a9a745d40bf8` |
| W1 | R12-F1-02 AUX-032.normal, invalid_boundary, permissions | Accepted: incomplete Windows manifest boundary witness; success route covered by F1-01. Permission policy remains unresolved per prior R4; no policy inferred. | `5edbfbf7b49c514f79a5d773abf38364560c585f` |
| W2 | R12-F2-01 BAR-002.physical_reads_writes, BAR-002.restart | Blocked at route/ownership boundary: task points to barcode scanner; print settings live in A02-W2-owned labels page. Existing witness verifies saved dialog options after AppStore reinitialization only. | none |
| W2 | R12-F2-05 INV-025.retry_idempotency | Accepted: per-warehouse in-flight print guard; overlapped dispatch is suppressed while a later explicit reprint remains possible. | `49c7d76` |
| W2 | R12-F2-04 DLV-004.retry_idempotency | Accepted owner request: A02-W3 already guards overlapping same-note dispatch; request a platform-observer witness for one held dispatch, duplicate tap suppression, and later explicit reprint. No A02 file edited. | request to A02-W3, pending |
| W3 | R12-F3-01 AUX-045.permissions | Accepted: empty-grant actor can clear ephemeral draft; SQLite witness confirms no conversation/turn writes. No production change. | `75496aa` |
| W3 | R12-F3-02 AUX-047.retry_idempotency | Accepted: unchanged normalized title returns before store write; repeat-rename UI/SQLite witness added. | `f4e44b2` |

All accepted worker commits above were pushed to their worker branches. Tests, Analyzer, Build, app, and Actions were not run. No PR was opened and no branch was merged.

## Active queue

- W1: R12-F1-02 (AUX-032 normal, invalid boundary, permissions); permission policy remains unresolved in prior R4 evidence, so no policy is inferred.
- W1: R12-F1-03 (AUX-032 physical reads/writes and restart).
- W2: R12-F2-09 (SAL-019.calculation) after the DLV-004 owner request.
- W3: R12-F3-04 (AUX-051.calculation and cross_module).
