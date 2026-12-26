# M03-W3 T01c Production Round 28 — Direct entitlement service axes

## Scope and disposition

Reviewed `AUX-078.retry_idempotency`, `.concurrency`, and `.failure_atomicity` against the pinned central ownership snapshot `78c54d9de4556c1e0d3ec93216329c5f79d5f00e`. Each current row is `PARTIAL / UNRESOLVED`. Worker proposal: retain `PARTIAL` and reclassify to `TEST_ONLY`, pending independent review. The central ledger is unchanged.

## Evidence

The shared existing witness is `test/runtime_audit_t01c_m03_w3_direct_entitlement_cache_test.dart`, file SHA-256 `566552453217e185fba4a45eb94393638cd4de4c7bb7b9bcfae86992ef9fcffd`:

- `.retry_idempotency`, lines 159-218: the same stable refresh token is submitted twice, both controlled responses are decoded/cached, request bodies are identical, and resulting token/entitlement remain stable.
- `.concurrency`, lines 87-157: two refresh service calls are held until both arrive; both results are cached; an independent SQLite read sees one row with Direct entitlement and the refreshed account token.
- `.failure_atomicity`, lines 220-278: the refresh endpoint returns 503; local cache replacement is skipped; byte-identical SQLite cache JSON and loaded token/entitlement are checked.

Round 27's unrun Settings Sync entry candidate (`test/runtime_audit_t01c_m03_w3_settings_update_and_entitlement_entry_test.dart:101-170`, SHA-256 `2222ad85fb8d66411978a5cbba2d20a06cb632c9eadb982818dac04ce7c321`) now covers the indexed parent route for one successful account-session refresh. Source route: `lib/features/settings/settings_page_sync.dart:105-107` into `lib/features/settings/settings_page_sync_configuration.dart:15-115`.

The service witnesses were not compiled or run, and the Round 27 candidate remains unrun. This evidence supports test-only follow-up; it does not establish server token rotation/deduplication or the Settings-card replay, overlap, and failed-refresh paths. The fallback store-entitlement path is also unobserved. Execution remains `NOT_RUN`; no acceptance is claimed. See the three adjacent per-key triage files.

## Scope counts

Combined worker proposals remain 42 `PARTIAL`, 4 `MISSING`, and 6 `BLOCKED`. Proposed categories now total 15 `UNRESOLVED`, 20 `TEST_ONLY`, 8 `IMPLEMENTATION_DEFECT`, 7 `ENVIRONMENT`, and 2 `FUNCTIONAL_DECISION`. Independent review must approve any central status/category changes.

No test, analyzer, build, app, browser, Actions, external service, or production data was run or contacted.
