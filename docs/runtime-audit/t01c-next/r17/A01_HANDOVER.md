# A01 R17 handover

## Scope and execution

A01 reviewed deliveries for all 42 assigned keys: W1 14/14, W2 14/14, W3 14/14. All three workers used `gpt-6-luna` with high reasoning. Every authored witness remains `NOT_RUN`; no tests, analyzer, build, application, or Actions were run. No central ledger was modified, and no PR was opened or merged.

The exact per-key record is [A01_PROGRESS.csv](A01_PROGRESS.csv). It records original ledger status, proposed status, source/test paths, selectors and lines, delivery commits, current source/test SHA-256 values, rationale, and gaps. Proposed dispositions are 37 `PARTIAL` and five `OWNER_DECISION`; these are recommendations for central review, not accepted or passed outcomes.

## Owner decisions and hard follow-ups

- **ACC-016.retry_idempotency (W1-01):** A03 owns the tax-profile writer in `lib/data/app_store_domains_security.dart`. A01 supplied a precise source patch request and a replay witness; no A03-owned implementation was changed.
- **SUP-002.retry_idempotency (W1-14):** A02-W2 owns supplier persistence. A01 supplied a precise source patch request and a replay witness; no A02-owned implementation was changed.
- **ACC-012.reversal (W2-01):** no supported reversal transition exists after cheque clearance. The owner must choose the business policy.
- **ACC-013.reversal (W2-03):** bounced-cheque reason/history is preserved; the owner must choose re-presentation or other reversal policy.
- **ACC-014.reversal (W2-05):** period-close history is retained; the owner must choose reopen versus forward correction.

These follow-ups do not block review of the other A01 keys.

## Evidence limits

- Expense catalog witnesses cover SQLite seams and the W2-12 widget route. W1 catalog concurrency/atomicity witnesses do not mount two independent Flutter dialogs; non-SQLite fallback behavior is not claimed.
- W1-02 models transfer and reconciliation reversals as separate service calls; it does not add an atomic combined compensation operation.
- Shift/receipt/statement PDF witnesses assert fixture-derived fields and embedded font output. They do not claim physical printer delivery.
- RPT-017 uses the ReportsPage snapshot service with an explicit month reference. ReportsPage has no user-selected date interval.
- Customer, expense statement, and individual expense print intent registries are process-local and retain up to the 256 newest completed intents. Older IDs and process restarts may dispatch again. Unknown printer outcomes require an explicit fresh-print confirmation; physical exactly-once delivery is not claimed.
- ACC-017 acquisition reversal is limited to active assets with no depreciation in an open period. ACC-018 reversal covers one asset's active depreciation schedule; broader multi-asset reversal is not claimed by that key.

## Integration and resume point

All reviewed code and witnesses are on `audit/t01c/next/r17-a01`, based on plan commit `c01d2d6bfcadfc00e4d51df84af9733cfa06044f`. Small reviewed batches were pushed with `[skip ci]`. During final reconciliation, the W3-04 ACC-017 acquisition reversal backend and witness were found on W3's branch but missing from the A01 integration branch. They have now been cherry-picked and reviewed as `db7b32a` with the plan record at `6c52293`. The acquisition UI action was already present in the integrated shared advanced-assets page from the ACC-018 change; W3-04 adds the service operation and its dedicated witness.

The branch head immediately before the progress/handover commit was `6c52293cc90995caa50d2f70d07bd7665ae4e983`, and `origin/audit/t01c/next/r17-a01` matched it. The final report commit will advance the branch; its exact remote hash is reported in the final response.

No further A01 worker keys remain. Central review, source-anchor reconciliation, owner follow-ups above, and any separately authorized runtime execution remain pending.
