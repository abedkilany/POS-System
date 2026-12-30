# R17 central review — batch 26

Source revision `7a763f4df4794d8c94f64c3d58dc5604e9c5bb3b`. Review of the 215 keys remaining after batch 25 is recorded in [the per-key dispositions](r17/R17_CENTRAL_TRIAGE_BATCH26.csv). All execution remains NOT_RUN.

## Result

- 3 additional scoped static acceptances, 212 open (114 PARTIAL, 98 MISSING), 2 owner-approved non-applicable.
- 3214 / 3426 applicable accepted (93.8120%). The original 3428-key denominator gives 93.7573%.
- Remaining responsibility is M01 59, M02 51, M03 102. These are routing assignments, with no claim that workers are active.
- 298 historical cells remain separately tracked. 22 historical-planning gaps remain open in the mandatory ledger.

## Scoped decisions

- **AUX-067.failure_atomicity** — The adapter requests the real loopback ICE endpoint, receives a 500, schedules its two-second retry and reconnects. The witness compares durable products, identity and sync tables before failure and after recovery. WebRTC negotiation is outside this scoped check. NOT_RUN. [Witness](https://github.com/abedkilany/POS-System/blob/7a763f4df4794d8c94f64c3d58dc5604e9c5bb3b/test/runtime_audit_r17_a04_w3_aux067_listener_failure_atomicity_test.dart#L44), SHA-256 `739212eda3e88f6b52ed4ab526be0f580e3a6ca7c3b14d50527cc77552072dd9`.
- **SYS-005.physical_reads_writes** — The recovery service receives a controlled claim and relay snapshot. Independent SQLite queries inspect identity, its mirror, API URL, cleared cursor and product payload against the recovered state. External provider delivery is simulated. NOT_RUN. [Witness](https://github.com/abedkilany/POS-System/blob/7a763f4df4794d8c94f64c3d58dc5604e9c5bb3b/test/runtime_audit_t01c_r17_a05_w2_sys005_failure_atomicity_test.dart#L297), SHA-256 `35a7127dc16c3ec1fc9e4ccce72068d6d10f6653369a1d5e292faf51861d9d87`.
- **SYS-005.restart** — After controlled Direct recovery, the witness flushes writes, closes the database, opens the same SQLite file and initializes a new AppStore. It checks identity and product in both SQLite and the reopened store. OS process restart is not claimed. NOT_RUN. [Witness](https://github.com/abedkilany/POS-System/blob/7a763f4df4794d8c94f64c3d58dc5604e9c5bb3b/test/runtime_audit_t01c_r17_a05_w2_sys005_failure_atomicity_test.dart#L539), SHA-256 `35a7127dc16c3ec1fc9e4ccce72068d6d10f6653369a1d5e292faf51861d9d87`.

## Held semantic cases

- **SYS-005.failure_atomicity** — The injected identity-write failure is before snapshot download. The later manifest failure explicitly leaves the recovered identity committed, matching the service's partial-recovery response at [lines 423–428](https://github.com/abedkilany/POS-System/blob/7a763f4df4794d8c94f64c3d58dc5604e9c5bb3b/lib/core/services/direct_control_plane_service_methods_02.dart#L423-L428). Full recovery compensation or an approved partial-recovery contract and matching witness are required.
- **SAL-013.calculation / SAL-019.calculation** — The tests call the print/share PDF service, but their literal-string extractor does not establish support for every font and stream encoding emitted. Verify decoding of the generated PDF and the formatted line and total values before acceptance.

## Remaining dispositions

The review file records the prior R17 rationale, inspected indexed source paths, candidate references and the next action per key. Source paths were read at the source revision. Filename matches are locators only. Earlier reported behavior is retained as a report, and no unverified candidate is promoted. The dispositions distinguish policy or contract, implementation, route or environment, limited scope, and missing evidence. Existing approved D01/D08/D09 policy must be applied within its documented scope before requesting another decision.

- OPEN_SCOPED_EVIDENCE: 98
- OPEN_IMPLEMENTATION_OR_CONTRACT: 53
- OPEN_POLICY_OR_CONTRACT: 18
- OPEN_INCOMPLETE_WITNESS: 2
- OPEN_SCOPE_LIMIT: 3
- OPEN_IMPLEMENTATION_RACE: 1
- OPEN_REFERENCE_OR_IMPORT: 1
- OPEN_AXIS_MISMATCH: 3
- OPEN_APPROVED_POLICY_OR_SEAM: 21
- OPEN_ROUTE_OR_ENVIRONMENT: 10
- ACCEPTED_NOT_RUN: 3
- OPEN_TEST_DEFECT: 1
- OPEN_NEGATIVE_WITNESS: 1

## Limits and next gate

T01c remains OPEN. No application code was changed. No tests, Analyzer, build, application, Actions, PR or main merge were run or requested by this review. Resolve the remaining per-key dependencies and re-review exact witnesses. Execution requires separate authorization. The routing and ledger are linked in [batch 26](R17_OPEN_ROUTING_BATCH26.csv) and [summary](summary.json).
