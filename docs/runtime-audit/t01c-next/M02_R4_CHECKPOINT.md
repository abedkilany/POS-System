# M02 R4 execution checkpoint

**Repository:** `abedkilany/POS-System`  
**Branch:** `audit/t01c/next/arch-m02-r4`  
**R10 base:** `ca70c8a96c23209604fcbdfbe91495d8e868286a`  
**Prior R3 handover:** [delivery report](https://github.com/abedkilany/POS-System/blob/6f8f299bafd04e55768bb37295182a048cc38dac/docs/runtime-audit/t01c-next/M02_R3_DELIVERY.md) · [evidence register](https://github.com/abedkilany/POS-System/blob/6f8f299bafd04e55768bb37295182a048cc38dac/docs/runtime-audit/t01c-next/M02_R3_EVIDENCE_REGISTER.csv)

## R10 batch 1 — sequences 1–5

This is a static review checkpoint. All five ledger states remain as assigned, and all execution states remain `NOT_RUN`. No ledger row is promoted and no runtime result is claimed.

| Seq | Requirement | Candidate evidence reviewed | What it supports | Remaining boundary / next action |
|---:|---|---|---|---|
| 1 | `SEC-014.physical_reads_writes` | `test/runtime_audit_w16_security_accounts_test.dart`, selectors `AUD-T01C-M02-SEC-014-PH-01`; R4 commit `565a1e47b6fc5f855b8e127bf8c4ae492a488d92`; SHA-256 `4bba39223e389723696d6c486e36b5cdd624d28f92b1c63b287d96f3493575aa` | New authored witness writes client identity and suspension keys, then independently reads `settings` and `local_key_values` rows and compares both mirrors. | It covers the local durable projection. The indexed LoginGate `syncNow` request/response and remote physical I/O are not asserted; retain the partial boundary and continue with a controlled receiver witness when feasible. |
| 2 | `SEC-014.restart` | Same file/commit/hash; selector `AUD-T01C-M02-SEC-014-R-01` | New authored witness closes/reopens the validated SQLite fixture, initializes a fresh AppStore and checks client/suspended/reason state plus a fresh SQLite row. | It does not drive the LoginGate resume button or a peer response; keep that transport boundary open. |
| 3 | `SET-012.sync` | Pinned witness `test/runtime_audit_w15_device_policy_test.dart`, revision `b928bdd2769aeb6673da9c183ed1074743c2dc24`, SHA-256 `e79e5d772c6a98c0d33770c0db9ee2f1a2284832f46e62528ebe774b37b3dab0`, selector `AUD-T01C-W15-009 persisted invoice print settings select configured output` | Concurrent identical profile writes, reload, real PrintService selection and a persisted store-profile sync payload are asserted. | This is local persisted/outbox evidence, not peer receipt/ACK or remote application. Keep the transport-scoped row partial. |
| 4 | `SET-015.sync` | Same pinned file/revision/hash, selector `AUD-T01C-W15-008 negative-cash setting gates the real cash outflow policy hook` | Profile sync payload and AccountingService policy consumer are checked across reload, then concurrent policy writes are followed by a durable reload. | No remote receiver/ACK is observed. Keep the transport-scoped row partial. |
| 5 | `BAR-002.failure_atomicity` | Pinned witness `test/runtime_audit_w10_barcode_test.dart`, revision `620119fe8537f593e0114be9d721182b243aec1d`, SHA-256 `3b9c65bed6e3040f7d622bc48a46ab67871670dba575d8d8668e7dd772ae120f`, selector `barcode print settings reject a missing required date` | The invalid required-date path leaves the two date preferences absent. | This is pre-write validation, not a late failure across sequential preference/logo writes and print dispatch. No assertion establishes a rolled-back postimage; keep partial and continue with the next assigned axis. |

The two `SEC-014` declarations were added in this branch and statically inspected. Tests were not run, as R10 prohibits test execution. Their exact source lines are 946–979 and 981–1011 in the referenced file.

## Resume point

Batch 1 sequences 1–5 are reviewed. The next assigned axis is sequence 6, `BAR-002.physical_reads_writes`, in R10 batch 1. Continue in assignment order, commit reviewed work in groups of 5–10 IDs, and after every push append the new IDs, witness paths/selectors/revisions/SHA-256, remaining boundaries and next sequence here. Preserve each status as not accepted until central review.

## Execution constraints

No tests, analyzer, build, application, or Actions were run. No application code or central ledger was edited. No merge to `main` or another architect branch was made.
