# R18 architect resumption review

The architect resumed the central branch at `68affb913cb3d1f273ef5cd738060b236941464e`. The active ledger and open routing are identified in [CHECKPOINT.md](CHECKPOINT.md). Every evidence item remains `NOT_RUN`.

| Delivery | Central finding |
| --- | --- |
| Prior W1 `e2c0972` | Verified ancestor. The later central credential integration at `68affb9` remains the authoritative witness source for AUX-080. |
| Prior W2 `9be9883` | Absent by ancestry and patch comparison. The Windows handoff receipt and separate technical-log assertion were incorporated as `7e498f6` and `229eb05`. |
| Prior W3 `c21c9bf` | Verified ancestor. The later scoped restore supersession guards remain in place. |
| Published `-resume` heads | `150d355`, `e677ce2`, and `df60d1d` are ancestors of the central branch. |

Three workers ran with `gpt-6-luna` at `high`. W1 handled account recovery, credential migration, entitlement and outbox evidence. W2 handled backup, restore and recovery evidence. W3 handled pairing, sync transport and monitoring. The architect reviewed the ledger, integrated selected source and witnesses, and implemented the inventory retry and accounting changes.

## Implemented decisions

| Requirement | Central integration |
| --- | --- |
| ACC-012.reversal | Future cheque clearances post and link a settlement journal using configured bank and receivables/payables roles. Reversal appends a compensating journal against the linked entry. Historical cleared cheques without an attributable original posting remain untouched. [Cheque workflow](../../../lib/core/services/accounting_service_cash_transfers.dart) |
| INV-002.sync | The branch sale warehouse setting travels with the incremental pull only on the authorized Direct peer scope. The receiver commits the selection and stable event before acknowledging it. [Direct protocol](../../../lib/core/services/direct_sync_protocol_service.dart) · [Branch selection](../../../lib/core/services/branch_sale_warehouse.dart) |
| AUX-069.cross_module | The active Sync Setup wizard restores the prior SQLite identity, Direct settings and transport progress after an initial snapshot failure before commit. Protected data allows a retry of the same consumed claim. When imported data has already committed, the durable snapshot receipt supports acknowledgement retry. [Setup wizard](../../../lib/features/settings/sync_setup_page_pairing.dart) |

## Open decisions and dependencies

| Requirement | Source boundary and evidence needed |
| --- | --- |
| AUX-063.reversal | The startup transaction commits batch cutover and the costing lock together. An exact pre-cutover database or an approved attributable repair preserving posted history is needed. [Cutover service](../../../lib/core/services/unified_batch_phase4_closure_service.dart) |
| AUX-073.reversal | Startup normalization deletes superseded rows and creates the one-active-row constraint. The typed export contains the active cost, without the original duplicate row IDs. Recovery needs the pre-normalization database or an approved isolated recovery scope. [Normalization](../../../lib/core/storage/sqlite/ventio_drift_database_methods_01.dart) |
| AUX-074.reversal | The foundation startup routine seeds defaults and updates system labels and drawer/location links. A prospective archive would capture current values. Recovery of already-rewritten values requires the verified earlier database or attributable source values. [Foundation migrations](../../../lib/core/storage/sqlite/ventio_drift_database_methods_08.dart) |
| SYS-036.retry_idempotency | The existing SQL editor transaction is not keyed to a stable operation or verified backup artifact. A verified pre-write image needs to cover the exact tables changed by supported write statements, and the durable receipt must commit with the authorized write. [SQL editor service](../../../lib/core/services/database_sql_editor_service.dart) |
| AUX-034.reversal | The archived build 63 installer matches the historical release manifest. Read-only PE inspection found empty embedded certificate directories in both build 63 and build 64. The Git/manifest hash comparison establishes artifact identity. Installed-version recovery still needs approved installer provenance, verified compatible pre-update data and a supported rollback pathway. [Recovery review](R18_A05_W2_PROGRESS.md) |

## Historical artifact search

The workspace, central Git history, and 53 archive or backup-named remote targets were searched for saved SQLite and backup artifacts. Four historical database blobs were inspected in read-only SQLite mode. All passed `PRAGMA quick_check`. No row contents were copied into this report.

| Git artifact | Read-only findings |
| --- | --- |
| `2cf6ad7:_inspect/ventio.sqlite`, blob `96aaf15a` | 207 existing batch cutover rows. The active product-cost unique index is present and the duplicate-group count is zero. All 21 sampled configured system labels match the migrated labels. |
| `fc20ced:_inspect/supplier_payables_corrected/ventio.sqlite`, blob `10834faa` | 276 existing batch cutover rows. The active product-cost unique index is present and the duplicate-group count is zero. 20 of the 21 sampled system labels match the migrated labels. |
| `cbe3d709:outputs/historical-product-split/ventio.sqlite.before_history_split_20260920_002555.bak`, blob `679235b6` | 209 existing cutover rows, no duplicate product-cost groups, active unique index present, and all 21 sampled system labels already match the migrated labels. |
| `cbe3d709:outputs/repair/ventio.sqlite.before_sales_return_repair_20260920_022039.bak`, blob `65f31c13` | 209 existing cutover rows, no duplicate product-cost groups, active unique index present, and all 21 sampled system labels already match the migrated labels. |

None of these artifacts establishes the required pre-change state for AUX-063, AUX-073 or AUX-074. The [worker review](R18_A05_W2_PROGRESS.md) records how isolated synthetic fixtures could exercise a future verified recovery path. These fixtures cannot identify the original rows or values of historical changes. Recovery remains open under D09.
