# M02-W2 continuation 149

**Prior head:** `987a4a5d259e88fe3af262fb728f24925502364e` (the architect CSV confirms this distinct row remains open).

**Agent configuration:** requested `gpt-6-luna` / `high`; no independent runtime configuration readback is exposed in this session.

**Execution:** extended the corrected profile failure witness to the exchange-rate field; structural checks only. No test, analyzer, build, application, or runtime execution. `SET-007.failure_atomicity` remains PARTIAL / NOT_RUN.

## SET-007 rate failure postimage

The profile save trigger rejects the settings-row write after the owner has cached and staged the attempted profile. The candidate now asserts that both durable event and pending-queue payloads include the attempted USD→LBP rate `93000`, while the durable profile rows remain preimages and a reload returns the old profile. This connects the exchange-rate configuration field to the already-characterized profile/outbox failure split; it is not a passing atomicity result.

## Structural checks

- `git diff --check` passed.
- CSV parsed structurally with 265 data rows, 10 headers, and the existing 9/10-column row-width shape.
- Evidence manifest JSON parsed successfully.
