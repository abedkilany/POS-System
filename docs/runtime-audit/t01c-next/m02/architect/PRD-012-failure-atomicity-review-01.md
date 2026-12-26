# PRD-012.failure_atomicity — manager review of W3 Priority A candidate

- Central source: `bdc5016d2a7b0d2ca4bc3f6ee958440aebfc8bf1`, current row `PARTIAL / UNRESOLVED / NOT_RUN`.
- Worker candidate: W3 commit `c7cd2692010f264b460af309cde45c976b595637`, retained in W3 branch `4c2c3911bbde814d534d91aea5c9f12e823a89e2`.
- Manager disposition proposal: retain `PARTIAL`; reclassify `UNRESOLVED` to `IMPLEMENTATION_DEFECT`. This is not an acceptance proposal and does not assert an executed failure.

## Review

The candidate matches the central evidence route: `lib/data/app_store_catalog_parties_expenses_catalog_parties.dart:379-456`, `replaceAndDeleteCatalogItem(type: 'unit', ...)`. It injects a deterministic product-row write abort after replacement work starts. The unrun witness at `test/runtime_audit_t01c_m02_w3_catalog_replace_failure_atomicity_test.dart:14-127`, selector `AUD-T01C-M02-W3-PRD-012-FA-01 unit replacement failure exposes split state`, SHA-256 `6d37f56284781aab2a0d636037378713bdb963862a84f690939605f340ddf848`, compares the changed cache, old durable product row, durable unit tombstone, and product-update/unit-delete pending-sync counts.

The production source mutates product/unit projections and records sync effects before `_saveDirty`. Dirty persistence starts product, unit, and sync writes separately; the candidate isolates a product-row abort while checking the other affected state groups. This is an appropriate suspected implementation defect and future regression witness. It is unrun, so its predicted postimage is not reported as observed and cannot be `ACCEPTED_NOT_RUN`.

## Proposed next step

Keep status `PARTIAL`; propose category `IMPLEMENTATION_DEFECT`. Minimal future remediation is a single atomic replacement boundary or explicit rollback/recovery for the product projection, unit tombstone, staged dirty rows, and outbox. Later authorized regression coverage should inject the same failure and assert the approved coherent preimage or recovery postimage across all four state groups. No production source or central ledger was changed; no test was run.

