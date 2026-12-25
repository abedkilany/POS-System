# M02-W2 continuation 164

**Prior head:** `c8255e20914ddf48e70f43f3450be4f09b66f7ff`.

**Agent configuration:** launched with `gpt-6-luna` / `high`; no independent runtime readback is exposed.

**Execution:** strengthened the existing unrun SET-015 failure witness with full profile/outbox postimages and reload outcome. No test, analyzer, build, application, or Actions execution. `SET-015.failure_atomicity` remains MISSING / NOT_RUN.

## SET-015 negative-cash policy failure postimage

With a `store_profile_v5` insert failure, the candidate now checks changed AppStore and AccountingService policy, unchanged settings and compatibility-mirror profile preimages, one durable event with the attempted `allowNegativeCashBalance` payload, and its event-linked pending/queue rows according to `is_synced`. After removing the trigger and reloading, it verifies the policy returns to the durable old value while the attempted event remains in loaded sync history. This completes the observed cross-store split and reload result; it does not prove atomicity, compensation, or an approved failure contract.

## Structural checks

- `git diff --check` passed.
- Evidence JSON parses and remains NOT_RUN.
- No test, analyzer, build, app, or Actions execution.
