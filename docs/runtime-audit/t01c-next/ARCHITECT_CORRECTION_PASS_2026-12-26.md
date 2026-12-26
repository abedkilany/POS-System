# Architect-owned correction pass — 2026-12-26

Owner authorized the architect to correct the eleven remaining proposals directly. Manager and worker refs remain untouched and paused. All source and witness changes in this pass remain NOT_RUN; Flutter/Dart SDK unavailable in this workspace. No CI or runtime execution was attempted.

## Duplicate delivery note print policy
Owner delegated the policy choice. For one delivery note on the same page, ignore duplicate taps while the print request is in flight, disable its action, and allow an explicit reprint after completion (including after failure). A different delivery note is not blocked. The guard is page-local and is not printer-side deduplication. No production branch merge is authorized here.

## Corrected evidence
- SAL-004.physical_reads_writes: populated sale preimage, complete row comparisons including sync queues.
- CSH-012.failure_atomicity: null-check results after awaiting WidgetTester.runAsync, preserving the exact receipt and full state comparison.
- DLV-004.concurrency: guard plus barrier-controlled test; a repeated tap in flight yields no extra dispatch, then later reprint is allowed.
- INV-009.failure_atomicity: full durable pre/post snapshots, stock projection and all three queue surfaces.
- INV-030.restart: isolated targeted witness, explicit warehouse selection, default quantity one, validated reopen and identity check.
- AUX-031.normal and AUX-031.invalid_boundary: explicitly injected manifest client, correct actual visible UI oracle for both responses.
- AUX-033.invalid_boundary: controlled raw HTTP client with held partial response and cancellation; cancel updates service-level state as well as the UI, checks exact partial bytes and absent installer registration.

## Held open — current transport mismatch
AUX-069.retry_idempotency, AUX-078.normal, AUX-078.physical_reads_writes cannot be honestly closed by fixing imports or restoring obsolete mock HTTP requests. The canonical source has retired the default DirectControlPlaneService HTTP client and the current SyncSetupPage uses UnifiedSyncFactory.directEngine. The old /api/sync/pairing/claim replay and /api/sync/entitlement fallback witnesses cannot evidence the current runtime. Do not reconnect the retired transport; derive the current Direct pairing/entitlement requirements and produce new isolated peer/engine witnesses or formally approve a changed requirement. No runtime verification claimed.
