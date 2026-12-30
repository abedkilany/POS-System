# R18-A03 W3 progress

Base: `4efb5d6db6d6b91571378a6703e3dc9b7edb3f9e`  
Branch: `audit/t01c/r18/a03`  
Execution: `NOT_RUN` (no test, Analyzer, build, app, or Actions run)

## Owned batch26 items

Reviewed the entries for `AUX-015.sync`, `INV-008.retry_idempotency`,
`INV-009.retry_idempotency`, `AUX-075.*`, `AUX-076.*`, and
`RPT-017.invalid_boundary` in `R17_OPEN_ROUTING_BATCH26.csv` and
`r17/R17_CENTRAL_TRIAGE_BATCH26.csv`.

### AUX-076.permissions: local monitoring mutations are now permission-gated

The advanced settings monitoring card and shared `SyncMonitoringSection` both
load Direct status during view initialization. Their load paths can also issue
`repairLegacyDirectDeviceLinks` to the remote control plane and persist local
Host Registry adoption. Previously those mutation paths only checked Host
identity and did not check `syncManage`; a view-only user could trigger them.

Both implementations now return before remote repair and local adoption unless
`AppPermission.syncManage` is present. Direct status reads remain available to
the monitoring view. Added
`test/runtime_audit_r18_a03_w3_aux076_permissions_test.dart` as a source-contract
regression test; it is authored only and remains `NOT_RUN`.

This closes the identified permission guard gap in source. Route-level runtime
and persistence outcomes remain unverified because execution is prohibited.

### AUX-075: repair/recovery/retry remain blocked on supported contract

The UI has a bulk legacy-link repair caller, but the central triage says this
operation is retired and has no authoritative receiver/readback. The service
caller posts a set of client IDs to `/api/sync/devices/repair-host-links`; it
does not attach a stable request ID or receive a durable replay receipt. There
is no fresh-app authoritative readback in the cited witness. Therefore a local
successful result cannot establish remote application, restart survival,
replay cardinality, concurrency, or cross-module behavior. Failure atomicity
also lacks a post-failure adoption contract and the prior physical check
omitted `lan_sync_settings_v2`.

The monitoring permission fix prevents unauthorized invocation, but does not
invent a replay/recovery contract or reinstate a retired route. `AUX-075.*`
stays open and `NOT_RUN` pending central/owner direction and supported receiver
readback. `AUX-076.sync` also remains open: D09's device-only rule was not
assumed to cover a key that D09 does not enumerate.

### INV-008 and INV-009: owner semantics and stable intent are missing

Batch26 records these as `OPEN_POLICY_OR_CONTRACT`. The source-facing inventory
actions do not carry a caller-provided stable request identity for these
operations. For INV-008, code cannot decide whether repeating the action is a
no-op or a new audited transition without owner semantics. For INV-009,
timestamp operation IDs do not distinguish a retry of one intent from a new
intent. A local transaction alone would not create a durable replay receipt or
prove cross-process/restart idempotency. No code behavior was changed pending
the required owner contract; both remain `NOT_RUN`.

### AUX-015 and RPT-017: evidence limits

`ProductCostRepairService.repair` wraps inventory batch/product-cost updates in
a SQLite transaction, but records business-change outbox entries afterward.
The source explicitly documents that outbox failure can follow a committed
repair and that retry may not rediscover the delta. Batch26 assigns the
manufacturing receiver handover to A02/A04; this worker did not alter the
service or claim a sync/ACK witness.

`ReportsPage` displays the current daily/monthly snapshot and does not expose a
user-selectable date interval. `ReportsSnapshotService` keys cached summaries
by store, report revision, and local reference date; the candidate file is
marked `FILENAME_MATCH_ONLY` and is not accepted evidence. The invalid-boundary
axis remains with A01/A06 for exact source/selector review and `NOT_RUN`.

## Files changed

- `lib/features/settings/settings_page_sync_monitoring.dart`
- `lib/features/shared/sync_monitoring_section_split_01.dart`
- `test/runtime_audit_r18_a03_w3_aux076_permissions_test.dart` (not run)
- `docs/runtime-audit/t01c-next/R18_A03_W3_PROGRESS.md`
