# R15 batch 21 merge authorization

**Current ledger: 3428 mandatory / 3133 ACCEPTED_NOT_RUN (91.3944%) / 295 open (177 PARTIAL, 111 MISSING, 7 BLOCKED).** T01c OPEN. All execution NOT_RUN.

Source `6320f0a417be7b54f0df0b7ae3356a74ad0a2279`: Existing public RecoveryDomainPort merge call now checks backupRestore and the same sensitive-action gate as import, before parsing or mutating state. Native fixture asserts a denied actor cannot merge or reach parser, exact customer/user/role/queue/event preimages, and authorized actor reaches parsing. Prior workflow test documents authorized merge behavior in memory. Test fixture bypasses interactive sensitive challenge as existing test design; production source gate is inspected. Scoped direct API authorization only; no separate UI entry point or durable merge success is asserted (SYS-003.normal remains blocked under D06). Execution NOT_RUN.

Remaining 7: SET-001.retry_idempotency, SEC-004.retry_idempotency, QUO-002.failure_atomicity, SYS-003.normal, SYS-043.failure_atomicity, AUX-064.sync, AUX-072.reversal.

---

# R15 batch 20 accounting master sync

**Current ledger: 3428 mandatory / 3132 ACCEPTED_NOT_RUN (91.3652%) / 296 open (177 PARTIAL, 111 MISSING, 8 BLOCKED).** T01c OPEN. All execution NOT_RUN.

Source `7711b2feea0472863bdf0ff9e036f6d6ada92389`: snapshot/delta maps and actual native receive path, company scope check, recheck permission at dispatch. Witness: `test/runtime_audit_w03_accounting_sync_test.dart:334`. Three static acceptances ACC-015/021/022.sync; existing pinned widget permissions witness complements the scoped dataset test. No live transport execution. All NOT_RUN.

Remaining 8: SET-001.retry_idempotency, SEC-004.retry_idempotency, QUO-002.failure_atomicity, SYS-003.normal, SYS-003.permissions, SYS-043.failure_atomicity, AUX-064.sync, AUX-072.reversal.

---

# R15 central blocked-case remediation — 2026-12-29

**Current ledger: 3428 mandatory / 3129 ACCEPTED_NOT_RUN (91.2777%) / 299 open (177 PARTIAL, 111 MISSING, 11 BLOCKED).** T01c OPEN. All execution NOT_RUN.

Source commits: `c36e36110d9bd623735d736033eb51af23a2596c`, `8a6d521cc9829d6a22ab2b9e2ebc7a4d5a23d363`. All source and ledger commits [skip ci]. No tests, analyzer, build, application or Actions executed.

## Accepted static (7)

- MFG-001.retry_idempotency: Stable request identity in the actual BOM create dialog and SQLite receipt saved with row/outbox; late outbox failure, concurrent replay, conflicting payload, reload and separate equal-valued intent are covered. Local authorized scope only, not remote exactly-once or recovery of UI token after process death. Execution NOT_RUN. `test/runtime_audit_r15_create_intents_test.dart:10`
- MFG-005.retry_idempotency: Stable request identity in actual manufacturing start dialog and SQLite receipt saved with row/outbox; late outbox failure, concurrent replay, conflicting payload, reload, distinct intent and exact create events covered. Local authorized scope only, not remote exactly-once or recovery of UI token after process death. Execution NOT_RUN. `test/runtime_audit_r15_create_intents_test.dart:10`
- INV-006.retry_idempotency: Actual waste dialog retains request ID for retry; SQLite receipt is in stock and journal transaction. Late receipt failure, concurrent replay, conflicting payload, reload, exact movements/journals/outbox and separate intent are asserted. Local authorized scope only. Execution NOT_RUN. `test/runtime_audit_r15_create_intents_test.dart:85`
- SYS-002.cross_module: Selected customer import exercises real native restore, preserves inventory batches/balances/operations, journals, product rows and identity, and publishes restore snapshot boundary; stock replacement now gated by selection and preview identifies stock group. Bounded customer selection, not every advanced-section combination. Execution NOT_RUN. `test/runtime_audit_r15_selected_restore_scope_test.dart:9`
- SYS-002.reversal: Explicit recovery through exported current preimage and same selected customer restore, with exact durable customer and inventory/financial state assertions. This is selected recovery, not ledger inversion or automated universal rollback. Execution NOT_RUN. `test/runtime_audit_r15_selected_restore_scope_test.dart:9`
- SYS-043.physical_reads_writes: Actual diagnostics control filters process-local trace only; preserves nontrace lines, exact settings/local KV/events/queue/pending preimages and rejects stale callback after permission revocation. No new persistence or transport is claimed. Execution NOT_RUN. `test/runtime_audit_r15_trace_scope_test.dart:13`
- SYS-043.restart: D08 retains process-local trace scope; fresh isolate initializes empty diagnostics and file-backed database reopen preserves identity and durable sentinel. No newly invented persistent trace or full process-launch execution is claimed. Execution NOT_RUN. `test/runtime_audit_r15_trace_scope_test.dart:71`

## Still blocked (11)

- SET-001.retry_idempotency: A repeated profile value is equivalent at the local scalar level. The trace exposes no request identity from which to infer the desired behavior of timestamps, versions and duplicated sync events. The approved contract must establish the replay boundary for profile updates and separately for initial identity.
- SEC-004.retry_idempotency: Replay the same intent with stable identity or a supported replay model and check resulting cardinality and side effects.
- QUO-002.failure_atomicity: Historical planning link has source evidence or a candidate locator, with no independent semantic certification of this exact function-axis pair in this review. Inject failure at a relevant commit stage and compare the durable, application-visible and queue effects within the affected transaction.
- ACC-015.sync: OD-021 requires authorized same-company synchronization. The existing full-store export confirms that the audited collection registry omits the two master-data families. The contradictory positive scenario was removed. Implementation evidence or a separately authorized application change is needed to prove delivery.
- ACC-021.sync: OD-021 requires authorized same-company synchronization. The existing full-store export confirms that the audited collection registry omits the two master-data families. The contradictory positive scenario was removed. Implementation evidence or a separately authorized application change is needed to prove delivery.
- ACC-022.sync: OD-021 requires authorized same-company synchronization. The existing full-store export confirms that the audited collection registry omits the two master-data families. The contradictory positive scenario was removed. Implementation evidence or a separately authorized application change is needed to prove delivery.
- SYS-003.normal: Historical planning link has source evidence or a candidate locator, with no independent semantic certification of this exact function-axis pair in this review. Show the indexed operation reaching the expected successful or independently observable result on the owning path.
- SYS-003.permissions: Drive the exact action as the relevant restricted actor, prove denial or authorized access, and assert side effects where applicable.
- SYS-043.failure_atomicity: Inject failure at a relevant commit stage and compare the durable, application-visible and queue effects within the affected transaction.
- AUX-064.sync: The migration moves inventory-classification value between accounts. The source links do not specify which synchronization representation is normative for that migration. Resolve whether the accounting snapshot, a delta, or another operation represents it and assert the specific emitted/applied result.
- AUX-072.reversal: Backfill is a marked startup conversion with transaction recovery. Its call surface does not provide the approved post-commit compensation or recovery semantics for already-converted inventory. A failed-transaction retry verifies a different axis.

SYS-043.failure_atomicity: process-local filter has no fallible durable commit; permission denial is not a commit failure. Do not invent persistence or silently remove applicability. SYS-002 acceptance is bounded to selected customer restore/recovery, not all advanced combinations. Local replay receipts do not establish cross-device exactly-once.
