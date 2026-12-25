# M02-W2 continuation 04

**Branch:** `audit/t01c/next/m02-w2`

**Prior branch head:** `54e76f5501292024c39350b72dfec73c401dba32`

**Agent configuration:** spawned with `gpt-6-luna` / `high`; the agent runtime does not expose a separate runtime receipt for independent inspection.

**Execution state:** `NOT_RUN`.

## Remaining MISSING cluster review

The current branch-local `M02-remaining.csv` snapshot still marks the following as `MISSING`. W2 did not add assertions because the existing route has no deterministic seam for the exact behavior or no approved behavior/identity contract. These rows remain open for architect reconciliation.

| Rows | Exact references | Concrete missing behavior or seam |
| --- | --- | --- |
| `SEC-014.normal`, `.permissions`, `.physical_reads_writes`, `.cross_module`, `.retry_idempotency`, `.concurrency`, `.failure_atomicity`, `.restart`, `.sync` | `lib/features/security/login_gate_page.dart:215-234`; `lib/features/security/login_gate_page_methods_01.dart:67-90`; `lib/core/sync_unified/unified_auto_sync_controller.dart:121-132` | The check-resume button calls `UnifiedSyncFactory.activeEngine(...).syncNow()` directly. The factory selects/constructs a concrete LAN or Direct transport and exposes no injected engine/adapter/client. A controlled result, physical postimage, failure point, replay identity, receiver/ACK, or overlap schedule cannot be established through the current UI seam. The view has no action-level permission gate; whether the suspended unauthenticated client should be authorized is an owner policy question. |
| `PRD-024.concurrency` | `lib/features/products/products_page_methods_02.dart:567-590`; `:606-678` | The private product-form continuation reads the entire `sale_quick_product_pages_v1` snapshot, checks for a product ID, mutates a slot, then writes the whole snapshot. No public quick-products owner, lock, transaction, or overlap barrier exists to deterministically prove a concurrent lost-update outcome through the real route. |
| `BAR-002.retry_idempotency` | `lib/features/barcode/barcode_labels_page.dart:186-219`; `:275-309`; `lib/core/services/barcode_label_pdf_service.dart:119-141` | The route saves print options/logo state then invokes external `Printing.layoutPdf`. There is no stable request identity, dedupe state, or injectable print adapter. A second print may be an intentional separate output; owner replay semantics are needed before duplicate output can be called a retry or asserted idempotent. |
| `AUX-061.failure_atomicity`, `.sync` | `lib/data/app_store_startup_migrations.dart:55-69` | Startup clears `active_user_v1` and `remember_login_v1` sequentially. A deterministic candidate already records a split on second-write failure, so failure atomicity remains open. The branch only clears local keys; it defines no sync payload/receiver/ACK contract, so sync applicability remains unresolved. |

The existing candidates for other W2 MISSING rows record duplicate effects or cache/SQLite divergence. Those findings do not prove safe replay or successful atomicity. No worker disposition or central ledger status was changed here.
