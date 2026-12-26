# M02-W2 continuation 170

**Prior head:** `3b1328a93432d99cca583ed0a8bcccd35f31f6b2`.

**Execution:** recorded exact final locators for the W14 and barcode candidates from continuation 169. No test, analyzer, build, app, runtime, or Actions execution. All listed keys remain PARTIAL / NOT_RUN.

## Final candidate locators

### W14 shared profile candidates

- `SET-004.concurrency` and `SET-022.concurrency`: test revision `3b1328a93432d99cca583ed0a8bcccd35f31f6b2`; `test/runtime_audit_w14_store_currency_test.dart:546-607`; selector `AUD-T01C-W14-SET-003-C-01 ... AUD-T01C-W14-SET-022-C-01 concurrent edits preserve one complete profile snapshot`; full-file SHA-256 `c051e8f5b769763b0beaa5f3f2dfc2bdf325274ddecbf9d2b0cbb7ca19e2c4ca`. Fixture uses isolated phase-5 SQLite AppStore and two explicit full profile snapshots. Expected result is a durable profile equal to the reloaded profile and to one coherent writer postimage. The test is NOT_RUN and has no deterministic overlap barrier.
- `SET-022.invalid_boundary`: same revision and file; lines `660-694`; selector `AUD-T01C-W14-SET-022-I-02 invalid persisted financial defaults normalize through AppStore reload`; same SHA-256. Fixture injects unsupported base/product/invoice/payment currency values into the stored settings JSON and compatibility mirror. Expected runtime defaults are USD; both malformed durable JSON rows remain unchanged. This is NOT_RUN and covers persisted malformed input, not UI entry.
- `SET-022.failure_atomicity`: existing test revision from the prior W14 witness; file lines `1099-1239`; selector `injected store-profile persistence failure leaves cache ahead of durable profile`. It checks attempted profile/event/pending payloads and unchanged durable profile preimage after a rejected settings insert; recovery reload returns the old profile. This remains negative split evidence and NOT_RUN.

### Barcode label candidates

- `BAR-002.physical_reads_writes`, `.failure_atomicity`, and `.restart`: test revision `3b1328a93432d99cca583ed0a8bcccd35f31f6b2`; `test/runtime_audit_t01c_m02_w2_barcode_print_replay_test.dart:89-201`; selector `AUD-T01C-M02-W2-BAR-002-RI-01 retry after rejected barcode print dispatches again`; full-file SHA-256 `e8e6d1c9af589c581936bd6ff558f7a34adcde2a1cb9aa3ee2f550c671fa01fe`. Fixture has one SQLite-backed product with fixed name/code/barcode. Expected persisted product fields remain unchanged before/after a false print result and a later accepted result; the saved `02/01/2026` production date is loaded by a remounted page. Candidate remains NOT_RUN. No PDF semantic-content or full process-restart assertion exists.
- `BAR-002.concurrency`: same revision and file; lines `204-281`; selector `AUD-T01C-M02-W2-BAR-002-C-01 separate label pages overlap platform jobs`; same SHA-256. Fixture renders two independent pages from one product and holds each printing callback on a completer. Expected concurrency result is two active jobs at once and unchanged durable product fields. Candidate is NOT_RUN and does not specify an output deduplication/ordering contract or inspect PDF contents.

## Structural checks

- `git diff --check` passed before the preceding commit.
- JSON evidence manifest parsing passed.
- No test or runtime execution.
