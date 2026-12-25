# M02-W2 continuation 03

**Base:** `163d964d3bed19ce13aacba0e2def5c6d3708f23`

**Current W2 branch head before this note:** `8b5864b28e271ebdfaff8d67a7577cf43b3ada23`
**Execution:** `NOT_RUN`; no app code changed and no test/analyzer/build/app/action was run.

## Scoped requirement review

### PRD-024.concurrency

`PRD-024` is “Add product to sales quick grid from Products.” The product form awaits `_addProductToQuickProducts` after product/price saves (`lib/features/products/products_page_methods_02.dart:567-590`). That private helper reads `sale_quick_product_pages_v1`, checks whether the product ID is already present, mutates a free slot, then awaits a whole-list `LocalDatabaseService.setString` (`:606-678`). There is no dedicated quick-product owner, transaction, lock, or injectable barrier. Two distinct product-form completions can read the same old page snapshot and overwrite each other; direct concurrent helper calls are inaccessible outside the private widget state. No deterministic, requirement-specific overlap assertion can be driven through an existing seam without adding app code or relying on widget scheduling. Keep the row open with the source-backed lost-update possibility as its technical scope.

### BAR-002.retry_idempotency

The label-print action persists multiple options and optional logo state, then calls `BarcodeLabelPdfService.printLabels` (`lib/features/barcode/barcode_labels_page.dart:186-219` and `:275-309`). The service delegates each call to `Printing.layoutPdf` with a generated PDF (`lib/core/services/barcode_label_pdf_service.dart:119-141`). There is no stable print request ID, deduplication store, or injectable print adapter at this route; repeated user print actions are also distinct intentional output requests absent an owner replay contract. The native print side effect cannot establish safe replay from current local persistence alone. Keep the row open pending a stable request identity and an approved duplicate-output contract; do not infer idempotency from the saved options.

## M02-W2 MISSING source-reference map

This is a reconciliation aid for the architect. It does not alter `M02-remaining.csv` or claim acceptance. The mapped rows remain `MISSING` and all witnesses remain `NOT_RUN`.

| Requirement | Technical source references | Remaining scope |
| --- | --- | --- |
| `SET-009.failure_atomicity` | `lib/data/app_store_identity_users.dart:64-90`; `lib/features/settings/settings_page_shortcuts_identity_widgets.dart:297-375` | On failed `app_identity_v1` persistence, restore the cache or define/approve the partial-failure outcome and witness it. |
| `SET-012.retry_idempotency` | `lib/features/settings/settings_page_financial_actions.dart:22-574`; `lib/data/app_store_persistence_sync_core_maintenance.dart:343-357` | Define whether repeating an identical print-profile save must deduplicate sync effects, including version/timestamp behavior. |
| `SET-012.failure_atomicity` | `lib/features/settings/settings_page_financial_actions.dart:22-574`; `lib/data/app_store_persistence_sync_core_maintenance.dart:343-357` | Define rollback/compensation across cached profile, settings row, and staged/durable sync effects. |
| `SET-014.retry_idempotency` | `lib/features/settings/settings_page_sections.dart:180-192`; `lib/features/settings/settings_page_organization_actions.dart:461-464`; `lib/data/app_store_persistence_sync_core_maintenance.dart:343-357` | Define replay identity and deduplication for the negative-stock profile setting and its sync side effects. |
| `SET-014.failure_atomicity` | `lib/features/settings/settings_page_sections.dart:180-192`; `lib/features/settings/settings_page_organization_actions.dart:461-464`; `lib/data/app_store_persistence_sync_core_maintenance.dart:343-357` | Define or implement rollback/compensation for the negative-stock profile mutation and witness its durable/cache postimage. |
| `SET-015.retry_idempotency` | `lib/features/settings/settings_page_sections.dart:198-210`; `lib/data/app_store_persistence_sync_core_maintenance.dart:343-357` | Define whether repeated negative-cash policy saves deduplicate `store_profile` events; current candidate observes two events. |
| `SET-015.failure_atomicity` | `lib/features/settings/settings_page_sections.dart:198-210`; `lib/data/app_store_persistence_sync_core_maintenance.dart:343-357` | Define or implement rollback/compensation when the durable profile write fails after cache mutation. |
| `SEC-006.failure_atomicity` | `lib/data/app_store_identity_users_credentials_persistence.dart:193-215`; `lib/data/app_store_identity_users.dart:631-639`; `lib/core/storage/sqlite/business_sqlite_store_sql_helpers.dart:230-275` | Define/implement cache and sync-intent rollback or compensation when typed user soft-delete persistence fails. |
| `SEC-009.failure_atomicity` | `lib/data/app_store_identity_users_authentication.dart:451-489`; `lib/data/app_store_identity_users.dart:631-639`; `lib/core/storage/sqlite/business_sqlite_store_sql_helpers.dart:230-275` | Define/implement cache and sync-intent rollback or compensation when typed role soft-delete persistence fails. |
| `SEC-014.normal` | `lib/features/security/login_gate_page.dart:215-234`; `lib/features/security/login_gate_page_methods_01.dart:67-90`; `lib/core/sync_unified/unified_auto_sync_controller.dart:121-132` | No injected engine/transport exists for the resume-status action; deterministic success observation needs a seam or transport fixture. |
| `SEC-014.permissions` | Same as `SEC-014.normal` | Prove access/denial for the restricted actor on the check-resume action; current page action has no scoped authorization gate or actor-driven witness. |
| `SEC-014.physical_reads_writes` | Same as `SEC-014.normal`; `lib/data/app_store_domains_runtime.dart:56-61` | Need a controllable sync invocation and direct read of the updated persisted suspension state. |
| `SEC-014.cross_module` | Same as `SEC-014.normal` | Need a deterministic receiving runtime/sync-state result; no injected receiver or ACK boundary is exposed. |
| `SEC-014.retry_idempotency` | Same as `SEC-014.normal` | No request identity or deduplicated sync contract is exposed for repeated check-resume invocations. |
| `SEC-014.concurrency` | Same as `SEC-014.normal` | No transport/engine injection or scheduling seam to assert overlapping resume checks and durable invariants. |
| `SEC-014.failure_atomicity` | Same as `SEC-014.normal` | No deterministic transport failure injection or approved partial sync/session failure contract. |
| `SEC-014.restart` | Same as `SEC-014.normal` | No controllable sync result to establish the restart postimage for the resumed client. |
| `SEC-014.sync` | Same as `SEC-014.normal` | No injected transport, normative payload, receiving-state assertion, or ACK contract. |
| `PRD-024.concurrency` | `lib/features/products/products_page_methods_02.dart:567-590`, `:606-678` | Private read-then-write helper has no serialization or overlap barrier; concurrent product additions can overwrite a shared stale page snapshot. |
| `BAR-002.retry_idempotency` | `lib/features/barcode/barcode_labels_page.dart:186-219`, `:275-309`; `lib/core/services/barcode_label_pdf_service.dart:119-141` | No stable print request identity, deduplication record, print adapter seam, or owner contract distinguishing replay from a second intentional print. |
| `AUX-061.failure_atomicity` | `lib/data/app_store_startup_migrations.dart:55-69` | The two session-key clears are sequential. A second-write failure leaves the durable flags split unless an approved recovery/rollback policy is added. |
| `AUX-061.sync` | `lib/data/app_store_startup_migrations.dart:55-69` | Startup clears local session keys only and has no sync owner, payload, receiving state, or ACK contract; sync applicability remains unresolved. |

## Existing negative candidates

The SET-009/SET-012/SET-015 and SEC-006/SEC-009/AUX-061 failure candidates in the W2 lane continue to document divergence or duplicate effects only. None proves safe idempotency or successful failure atomicity; no row is promoted by this note.

## SET-014 negative-stock policy

The public Settings `SwitchListTile` for `allowNegativeStock` invokes `store.runtime.updateStoreProfile(profile.copyWith(allowNegativeStock: value))` (`lib/features/settings/settings_page_sections.dart:178-194`). The public runtime owner reaches `updateStoreProfile`, which mutates `_storeProfile`, records a profile sync change, then awaits dirty persistence (`lib/data/app_store_persistence_sync_core_maintenance.dart:343-357`). Added two `NOT_RUN` candidates in `test/runtime_audit_t01c_m02_w2_negative_stock_replay_failure_test.dart`: identical values generate two durable `store_profile` events, and a settings-row trigger leaves cache changed while the SQLite profile row stays unchanged. These are negative behavior findings; `SET-014.retry_idempotency` and `.failure_atomicity` remain open pending a replay contract and rollback/compensation behavior.

Added `AUD-T01C-M02-W2-SET-014-I-01` to the Settings widget test. It persists the malformed string `'true'` for the boolean `allowNegativeStock`, reloads the runtime profile, then verifies the general Settings switch renders false while a direct SQLite `settings` query still sees the malformed string. The normalization comes from `lib/models/store_profile_split_02.dart:495-519,713`; the public switch is `lib/features/settings/settings_page_sections.dart:178-194`. This supplies a requirement-specific candidate for `SET-014.invalid_boundary`.

The replay candidate also makes independent direct SQLite reads for `SET-014.physical_reads_writes` and `SET-014.sync`: it queries the `store_profile_v5` setting and both exact persisted sync-event payloads. It only claims local event serialization, not remote delivery or ACK. The manifest records these candidate axes for independent architect review; no central status was changed.

## SET-007 exchange-rate policy

The indexed public route is `_editExchangeRate` in `lib/features/settings/settings_page_financial_actions.dart:448-572`, opened by the currency/pricing settings card at `lib/features/settings/settings_page_sections.dart:624-665`. Save parses the rate and returns without closing or persisting when the rate is `<= 0` or the selected currencies match (`financial_actions.dart:533-550`). Added `AUD-T01C-M02-W2-SET-007-I-01` to the Settings widget test; it submits zero through this dialog and directly checks the cached profile, durable `store_profile_v5` row, and durable event count remain unchanged.

Added a separate `SET-007-C-01` exchange-rate concurrency candidate in `test/runtime_audit_t01c_m02_w2_exchange_rate_concurrency_test.dart`. It overlaps two different rate edits, directly reads the reloaded SQLite profile, requires the final rate ID/value and legacy rate to match one complete writer, and checks both exact durable sync payloads remain internally consistent. This is distinct from SET-014's negative-stock field, but remains `NOT_RUN` for independent review.

`SET-007.failure_atomicity` remains unresolved. The broad W14 candidate `test/runtime_audit_w14_store_currency_test.dart:871-924` expects the cached profile to remain unchanged after an injected store-profile insert failure, but source order assigns `_storeProfile` and records a sync change before `_saveDirty` (`lib/data/app_store_persistence_sync_core_maintenance.dart:343-357`). The unrun expectation does not prove rollback for an exchange-rate edit. Leave the status open until a rate-specific post-failure state is established or the owner path implements/defines rollback or compensation.

The reference map above is tied to the current M02-W2 `MISSING` inventory snapshot (22 rows); its references are source locators for architect reconciliation, not proof that any requirement is covered.
