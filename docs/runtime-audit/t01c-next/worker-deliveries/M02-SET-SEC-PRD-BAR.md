# M02 settings, security, product, and barcode evidence review

Read-only source review on base `cd777be4f72ff52064c5c1b230ab7a16f04b9c5a`.
No application code or central ledger file was changed. No test, analyzer,
build, application, or Actions execution was performed. All observations are
static; this note does not change any ledger disposition.

## Scope and evidence availability

The reviewed open rows are 84 M02 keys: 38 `SET-*`, 27 `SEC-*`, 12 `PRD-*`,
and 7 `BAR-*`. In this base checkout, the ledger's `witness_path` is absent
for these referenced evidence files:

- Settings: `runtime_audit_t01c_m02_w3_currency_decimal_ui_boundary_test.dart`,
  `runtime_audit_t01c_m02_w2_device_name_failure_atomicity_test.dart`,
  `runtime_audit_t01c_m02_w2_print_settings_retry_test.dart`,
  `runtime_audit_t01c_m02_w2_negative_stock_replay_failure_test.dart`,
  `runtime_audit_t01c_m02_w2_negative_cash_replay_failure_test.dart`, and
  `runtime_audit_t01c_m02_w2_barcode_feedback_failure_atomicity_test.dart`.
- Security: `runtime_audit_t01c_m02_w2_initial_bootstrap_failure_atomicity_test.dart`,
  `runtime_audit_t01c_m02_w1_logout_failure_atomicity_test.dart`,
  `runtime_audit_t01c_m02_w1_role_delete_failure_postimage_test.dart`,
  `runtime_audit_t01c_m02_w1_support_reset_retry_recovery_test.dart`,
  `runtime_audit_t01c_m02_w1_registration_local_failure_atomicity_test.dart`,
  and `runtime_audit_t01c_m02_w3_suspension_restart_test.dart`.
- Product: `runtime_audit_t01c_m02_w2_brand_replay_test.dart`,
  `runtime_audit_t01c_m02_w1_product_price_override_update_failure_atomicity_test.dart`,
  and `runtime_audit_w10_pricing_test.dart`.
- Barcode: `runtime_audit_w10_barcode_test.dart`,
  `runtime_audit_t01c_m02_w2_barcode_print_replay_test.dart`, and
  `runtime_audit_t01c_m02_w1_batch_barcode_failure_atomicity_test.dart`.

The PRD-007 brand replay and BAR-002 barcode print replay files above are
absent from this base checkout but present in archived commits. They were
reviewed statically as `NOT_RUN` candidates: PRD-007 at
`66cb75682bdf70116e694d0a5e1ed1f03d96a383` (file lines 10-16, 34-74) and
BAR-002 at `4cec6035c0abbbf4ab051336309a711c424b2c1d` (file lines 18-19,
20-46, 54-55, 93-132). These candidates do not prove accepted idempotency.

The checkout does contain `test/runtime_audit_w14_store_currency_test.dart`,
but its store-profile failure case at lines 855–909 asserts rollback as an
expected outcome. It was not run, and the production method mutates in-memory
profile state and records the sync event before the durable save (see
`lib/data/app_store_persistence_sync_core_maintenance.dart:343-357`). That
assertion is not proof of a successful rollback or of current behavior.

## SET — store profile and settings

Open keys:

- Blocked replay-contract keys: `SET-001.retry_idempotency`,
  `SET-002.retry_idempotency`, `SET-003.retry_idempotency`,
  `SET-004.retry_idempotency`, `SET-005.retry_idempotency`,
  `SET-006.retry_idempotency`, `SET-007.retry_idempotency`,
  `SET-008.retry_idempotency`, `SET-020.retry_idempotency`, and
  `SET-022.retry_idempotency`.
- Partial failure-atomicity keys: `SET-001.failure_atomicity`,
  `SET-002.failure_atomicity`, `SET-003.failure_atomicity`,
  `SET-004.failure_atomicity`, `SET-005.failure_atomicity`,
  `SET-006.failure_atomicity`, `SET-007.failure_atomicity`,
  `SET-008.failure_atomicity`, `SET-020.failure_atomicity`, and
  `SET-022.failure_atomicity`.
- Other partial keys: `SET-001.sync`, `SET-004.concurrency`,
  `SET-005.invalid_boundary`, `SET-007.concurrency`, `SET-008.cross_module`,
  `SET-008.concurrency`, `SET-009.failure_atomicity`,
  `SET-012.retry_idempotency`, `SET-012.failure_atomicity`, `SET-012.sync`,
  `SET-014.retry_idempotency`, `SET-014.failure_atomicity`,
  `SET-015.retry_idempotency`, `SET-015.concurrency`,
  `SET-015.failure_atomicity`, `SET-015.sync`, and
  `SET-018.failure_atomicity`, `SET-022.concurrency`.

Source anchors: `updateStoreProfile` requires settings permission, replaces
the in-memory profile/configures accounting, records a `store_profile` sync
change, then calls `_saveDirty` (`lib/data/app_store_persistence_sync_core_maintenance.dart:343-357`).
The observable order leaves a real failure-atomicity concern: if durable
storage fails after those mutations, this method contains no local rollback
or compensation. Repeated calls also create a new sync change each time;
the method accepts no request/replay key. Whether same-value requests should
advance timestamps or emit one or multiple sync events is a policy contract,
so the ten replay keys remain appropriately blocked pending that decision.
Local change creation does not prove remote application for `*.sync`.

`SET-005.invalid_boundary`'s cited boundary test file is absent at this base;
the exact malformed, duplicate, unsupported, and full-range UI cases therefore
cannot be reviewed from the referenced witness here. The `SET-009`, `SET-012`,
`SET-014`, `SET-015`, and `SET-018` cited failure/retry witness files are also
absent. No new assertion is claimed for those keys. Do not promote them on
this note alone.

## SEC — identity, users, roles, and sync security

Open keys:

- `SEC-001.retry_idempotency` (missing), `SEC-001.failure_atomicity` (partial),
  `SEC-003.failure_atomicity` (partial), `SEC-004.retry_idempotency` (blocked),
  `SEC-005.retry_idempotency` (missing), `SEC-006.failure_atomicity` (partial),
  `SEC-007.retry_idempotency` (missing), `SEC-008.retry_idempotency` (missing),
  `SEC-009.failure_atomicity` (partial), `SEC-010.retry_idempotency` (missing),
  `SEC-010.failure_atomicity` (partial), `SEC-011.retry_idempotency` (missing),
  `SEC-011.failure_atomicity` (partial), `SEC-012.retry_idempotency` (missing),
  `SEC-012.concurrency` (missing), `SEC-012.failure_atomicity` (partial),
  `SEC-013.retry_idempotency` (missing), `SEC-013.failure_atomicity` (partial),
  `SEC-014.normal` (missing), `SEC-014.permissions` (missing),
  `SEC-014.physical_reads_writes` (partial), `SEC-014.cross_module` (missing),
  `SEC-014.retry_idempotency` (missing), `SEC-014.concurrency` (missing),
  `SEC-014.failure_atomicity` (missing), `SEC-014.restart` (partial), and
  `SEC-014.sync` (missing).

Source anchors: settings identity updates normalize and validate before
mutation; `updateAppIdentity` then assigns `_appIdentity`, writes local
identity, records sync, persists sync state, and updates active transport
(`lib/data/app_store_identity_users.dart:349-370`). Setup identity follows a
separate path and updates local identity and active transport without the
same sync sequence (`:333-347`). User updates and deletes mutate `_users`,
record a change, and then persist roles/users and sync (`lib/data/app_store_identity_users_credentials_persistence.dart:145-190,193-220`).
These paths show potentially split failure boundaries but do not prove
rollback, retry deduplication, durable restart behavior, or receiver effects.

The security replay rows requiring a contract (`SEC-001`, `SEC-004`,
`SEC-005`, `SEC-007`, `SEC-008`, `SEC-010`, `SEC-011`, `SEC-012`, and
`SEC-013`) cannot be accepted from value equality alone; registration and
remote sync need a defined request identity and an observable receiver.
`SEC-014` rows are especially unsupported by the absent suspension witness;
no controlled transport receiver or permission contract is present in these
paths. Permission and cross-module obligations therefore remain unresolved.

## PRD — products and prices

Open keys: `PRD-001.retry_idempotency`, `PRD-001.failure_atomicity`,
`PRD-007.retry_idempotency`, `PRD-012.failure_atomicity`,
`PRD-015.retry_idempotency`, `PRD-016.failure_atomicity`,
`PRD-017.failure_atomicity`, `PRD-020.concurrency`,
`PRD-020.failure_atomicity`, `PRD-021.failure_atomicity`,
`PRD-023.retry_idempotency`, and `PRD-024.failure_atomicity`.

`addOrUpdateProduct` derives authoritative stock from SQLite, validates the
product, mutates the in-memory product/indexes and derived price/cost state,
records sync, and only then persists (`lib/data/app_store_catalog_parties_expenses.dart:78-176`).
This call order does not establish atomicity on save failure or concurrent
updates. Product creation with opening stock has a subsequent separate
movement path (`:177-180,242-280`), so one product-save witness cannot prove
stock/cost atomicity across both operations. Price override edit failure
evidence and the W10 pricing test cited in the ledger are absent at this
base; no arithmetic, cost, or durable failure invariant can be independently
certified from them here. Keep all 12 rows partial. The archived PRD-007
witness inserts a brand, repeats the same operation, and asserts one durable
row plus both create and update sync effects
(`66cb75682bdf70116e694d0a5e1ed1f03d96a383`, lines 34-69). That characterizes
the local effects of both calls; it does not establish replay deduplication
or a remote receipt. Do not accept `PRD-007.retry_idempotency` as idempotent
from this candidate.

## BAR — barcode and print

Open keys: `BAR-002.physical_reads_writes`, `BAR-002.retry_idempotency`,
`BAR-002.concurrency`, `BAR-002.failure_atomicity`, `BAR-002.restart`,
`BAR-003.failure_atomicity`, and `BAR-004.concurrency`.

Barcode batch generation loops through products and calls product update once
per missing code (`lib/features/barcode/barcode_labels_page.dart:138-160`);
the batch is not expressed as one transaction in this caller. Printing maps
selected product/unit/barcode/price/currency/quantity values into label items
and opens the options dialog (`:186-209`); this does not prove successful
physical printing, retry deduplication, or concurrent/restart behavior. The
feedback settings service writes sound, vibration, and volume keys in three
sequential calls (`lib/core/services/barcode_feedback_service.dart:71-78`),
which exposes a potential partial-write boundary but not rollback. The
archived BAR-002 witness submits the same print intent after a rejected
platform attempt and observes that layout dispatch occurs again. It asserts
two document callbacks and unchanged print options/product barcode
(`4cec6035c0abbbf4ab051336309a711c424b2c1d`, lines 20-46, 93-132). This
characterizes retry dispatch after rejection; it has no replay receipt and
does not prove deduplication or at-most-once physical printing. It is a
`NOT_RUN` candidate, not proof of accepted idempotency. The batch-failure and
W10 barcode tests are absent in this base; `BAR-004.concurrency` has no
witness claim. No evidence supports promoting these rows.

## Disposition

No row in these four groups is newly accepted by this review. The practical
findings are separated from required decisions: (1) settings and identity
mutate state before all persistence operations complete, and barcode feedback
persists settings sequentially; these are implementation failure-split
concerns; (2) profile and identity replay semantics, remote sync acceptance,
and registration replay identity require approved functional/transport
contracts; (3) cited witness artifacts missing from this exact base must be
restored or replaced before their claims can be independently checked.
