# M02-W2 continuation 179 — PRD-020 concurrent history candidate

**Candidate commit:** `4128d0dbfe93c056cb6a90ef981af3efed6b8002` on `audit/t01c/closeout/m02/w2`.

**Proposal for manager review:** `PRD-020.concurrency` → `PARTIAL / IMPLEMENTATION_DEFECT / NOT_RUN`. This is a suspected source defect classification proposal, not acceptance. The test was not run and the predicted loss is not reported as an observed production result.

## Exact witness and source conflict

- Test revision: `4128d0dbfe93c056cb6a90ef981af3efed6b8002`
- Path: `test/runtime_audit_t01c_m02_w2_supplier_price_concurrency_test.dart`
- Selector: `AUD-T01C-M02-W2-PRD-020-C-01 concurrent supplier cost edits expose stale history postimage`
- Candidate lines: `15-145`
- Full-file SHA-256: `bad4984f037c23665a0e30e7a82acec368854ce6ad940b1124dc7faa03bd7b26`
- Indexed owner: `store.commerce.addOrUpdateSupplierProductPrice`; the candidate invokes it twice concurrently with the same stale caller snapshot.
- Source behavior: `lib/data/app_store_supplier_insights.dart:240-285` reads the current cache row as `previous`, but initializes new history from the caller's `price.priceHistory`, then appends only `previous.cost → price.cost` before replacing the cache row. With both supplied intents based on the original cost-2 model, the second intent carries an empty stale history even after the first one has advanced the cached value.
- Independently checked postimages: cache and typed SQLite row end at cost `3.5`, version `3`, with only one retained `2.5 → 3.5` history step. The two direct ordered update-event payloads retain both transitions (`2 → 2.5` and `2.5 → 3.5`), and each event has one matching pending-sync and queue row. Thus the predicted loss is specifically in the current entity history postimage, not absence of update events.

This strengthens the prior candidate by tying both concurrent calls to their exact durable event payloads and outbox rows, and by asserting the old and new amounts in the retained row history. It documents a concrete stale-history overwrite boundary for independent manager defect review. No production source changed.

**Future remediation dependency:** authorize a source change that merges from the latest entity history or serializes/rejects stale concurrent updates, then re-review this same fixture against the corrected outcome. No owner decision or test execution was used to infer the failure.
