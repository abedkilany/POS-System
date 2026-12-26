# M03 W1 production round 54 — SYS-007 reset failure review

- Requested model / effort: `gpt-6-luna / high`.
- Runtime model / effort: worker assignment is `gpt-6-luna / high`; environment introspection is unavailable.
- Execution state: `NOT_RUN`. No tests, analyzer, build, app, or Actions command was run.
- Ownership: `M03-W1`; current central ownership ledger `78c54d9de4556c1e0d3ec93216329c5f79d5f00e`.
- Source snapshot reviewed: `02b8cef554d2caf26b485b6813e366963d97ee49`.
- Proposed disposition: retain current central `PARTIAL / UNRESOLVED`. Earlier round 06 described this candidate as MISSING under a stale checkpoint; the current `after_status` and category above are authoritative.

## Source and witness

The Settings Backups confirmation path ends at `settings_page_backup.dart:851-857` and calls `store.recovery.factoryResetLocalDevice()` at line 853. `factoryResetLocalDevice` clears business collections and sync queues in memory and resets identity at `app_store_persistence_sync_core_maintenance.dart:28-65`. It then persists device ID and identity (`:66-70`), clears user/settings and cursor keys (`:71-78`), and only afterward calls `_saveAll()` (`:79-93`). A failure writing `products_v4` can therefore leave the product row at its prior durable value after in-memory products were cleared and identity/reset-related settings were already changed. This source order supports a partial failure split; it does not establish transaction rollback for the whole reset.

Existing unrun candidate: `test/runtime_audit_t01c_m03_w1_settings_business_reset_failure_atomicity_test.dart`, selector `Settings business reset failure leaves durable product preimage and cleared runtime state`, lines 21-110. The widget flow reaches the actual Settings reset button and owner-password confirmation, injects a SQLite abort on `products_v4`, then queries persisted product and identity rows and compares runtime product, identity and queue state. SHA-256: `4712be7cdc3943027743f4ac3057f4d128cc6d59028b4a235e5be801c227fc13`.

Source SHA-256 values: `4c1a36a9729f3410db2613dc079a3376ee13b51b2a10c7dabe3b8b2a049eb35c` (`settings_page_backup.dart`) and `990ce8494034e8cb55d34ca9cfc4e79a5a6d3a7be2c10fb140260a841cd2d9fa` (`app_store_persistence_sync_core_maintenance.dart`).

## Proposed future invariant and focused test

No production change is authorized. Future reset implementation should either commit the reset's durable rows/settings as one transaction before publishing the reset runtime state, or provide an explicit recoverable reset marker/compensation contract. The focused witness should inject a failure at each durable boundary and independently assert runtime plus SQLite preimages or the complete reset postimage, including identity, products, users, and sync queue. Current witness covers only the products write failure. Execution remains `NOT_RUN`.
