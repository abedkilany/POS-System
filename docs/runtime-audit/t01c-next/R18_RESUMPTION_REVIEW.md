# R18 architect resumption review

The architect resumed the central branch at `68affb913cb3d1f273ef5cd738060b236941464e`. The active ledger and open routing are identified in [CHECKPOINT.md](CHECKPOINT.md). Every evidence item remains `NOT_RUN`.

| Delivery | Central finding |
| --- | --- |
| Prior W1 `e2c0972` | Verified ancestor. The later central credential integration at `68affb9` remains the authoritative witness source for AUX-080. |
| Prior W2 `9be9883` | Absent by ancestry and patch comparison. The Windows handoff receipt and separate technical-log assertion were incorporated as `7e498f6` and `229eb05`. |
| Prior W3 `c21c9bf` | Verified ancestor. The later scoped restore supersession guards remain in place. |
| Published `-resume` heads | `150d355`, `e677ce2`, and `df60d1d` are ancestors of the central branch. |

Three workers ran with `gpt-6-luna` at `high`. W1 handled account recovery, credential migration, entitlement and outbox evidence. W2 handled backup, restore and recovery evidence. W3 handled pairing, sync transport and monitoring. The architect reviewed the ledger, integrated selected source and witnesses, and implemented the inventory retry and accounting changes.

## Open decisions and dependencies

| Requirement | Source boundary and evidence needed |
| --- | --- |
| ACC-012.reversal | `settleCheque` changes the cheque status and writes an audit row. The active route never writes `settlement_entry_id` or posts a linked settlement journal. The owner authorized linked settlement posting for future clearances using configured roles. Existing historical cleared cheques without a link need an attributable original posting before any correction. [Cheque workflow](../../../lib/core/services/accounting_service_cash_transfers.dart) |
| INV-002.sync | The setting is already branch-keyed locally. The generic incremental export has no authenticated recipient-branch parameter. A receiver-only guard would still send a branch setting to recipients outside that branch. The route needs branch-aware delivery and a durable receiver readback. [Setter](../../../lib/data/app_store_core_loading.dart) · [Incremental export](../../../lib/data/app_store_backup_recovery_snapshot_crypto.dart) |
| AUX-063.reversal | The startup transaction commits batch cutover and the costing lock together. An exact pre-cutover database or an approved attributable repair preserving posted history is needed. [Cutover service](../../../lib/core/services/unified_batch_phase4_closure_service.dart) |
| AUX-073.reversal | Startup normalization deletes superseded rows and creates the one-active-row constraint. The typed export contains the active cost, without the original duplicate row IDs. Recovery needs the pre-normalization database or an approved isolated recovery scope. [Normalization](../../../lib/core/storage/sqlite/ventio_drift_database_methods_01.dart) |
| AUX-074.reversal | The foundation startup routine seeds defaults and updates system labels and drawer/location links. A prospective archive would capture current values. Recovery of already-rewritten values requires the verified earlier database or attributable source values. [Foundation migrations](../../../lib/core/storage/sqlite/ventio_drift_database_methods_08.dart) |
| SYS-036.retry_idempotency | The existing SQL editor transaction is not keyed to a stable operation or verified backup artifact. A verified pre-write image needs to cover the exact tables changed by supported write statements, and the durable receipt must commit with the authorized write. [SQL editor service](../../../lib/core/services/database_sql_editor_service.dart) |
| AUX-034.reversal | The installed-version recovery contract needs the approved previous installer and a compatible verified pre-update backup. The Windows browser handoff receipt provides accepted dispatch metadata. [Recovery review](R18_A05_W2_PROGRESS.md) |

## Historical artifact search

The workspace, central Git history, and 53 archive or backup-named remote targets were searched for saved SQLite and backup artifacts. Four historical database blobs were inspected in read-only SQLite mode. All passed `PRAGMA quick_check`. No row contents were copied into this report.

| Git artifact | Read-only findings |
| --- | --- |
| `2cf6ad7:_inspect/ventio.sqlite`, blob `96aaf15a` | 207 existing batch cutover rows. The active product-cost unique index is present and the duplicate-group count is zero. All 21 sampled configured system labels match the migrated labels. |
| `fc20ced:_inspect/supplier_payables_corrected/ventio.sqlite`, blob `10834faa` | 276 existing batch cutover rows. The active product-cost unique index is present and the duplicate-group count is zero. 20 of the 21 sampled system labels match the migrated labels. |
| `cbe3d709:outputs/historical-product-split/ventio.sqlite.before_history_split_20260920_002555.bak`, blob `679235b6` | 209 existing cutover rows, no duplicate product-cost groups, active unique index present, and all 21 sampled system labels already match the migrated labels. |
| `cbe3d709:outputs/repair/ventio.sqlite.before_sales_return_repair_20260920_022039.bak`, blob `65f31c13` | 209 existing cutover rows, no duplicate product-cost groups, active unique index present, and all 21 sampled system labels already match the migrated labels. |

None of these artifacts establishes the required pre-change state for AUX-063, AUX-073 or AUX-074. The [worker review](R18_A05_W2_PROGRESS.md) records how isolated synthetic fixtures could exercise a future verified recovery path. These fixtures cannot identify the original rows or values of historical changes. Recovery remains open under D09.
